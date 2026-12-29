#!/bin/sh

LOG_FILE="/var/log/autosign.log"
STATUS_FILE="/tmp/autosign_status.txt"
STATUS_LOCK="/tmp/autosign_status.lock"
UCI_LOCK="/tmp/autosign_uci.lock"
LOG_LOCK="/tmp/autosign_log.lock"
RUN_PID_FILE="/tmp/autosign_running.pid"
MAX_LOG_LINES=200
MAX_JOBS=4
CONFIG_NAME="autosign"

NL='
'
CR=$(printf '\r')
TAB='	'
HAS_CURL=""
HAS_GZIP=""
LOG_BUFFERED=0
LOG_BUF=""
[ -d "${LOG_FILE%/*}" ] || mkdir -p "${LOG_FILE%/*}" 2>/dev/null

trap 'rm -f /tmp/autosign_req.$$* /tmp/autosign_notify.$$* /tmp/autosign_inline_*.$$.sh /tmp/autosign_status.txt.tmp.$$* /tmp/autosign_job.$$* 2>/dev/null; [ -f "$RUN_PID_FILE" ] && [ "$(cat "$RUN_PID_FILE" 2>/dev/null)" = "$$" ] && rm -f "$RUN_PID_FILE" 2>/dev/null' EXIT INT TERM

. /lib/functions.sh

_acquire_lock() {
	local lk="$1" try=0
	while ! mkdir "$lk" 2>/dev/null; do
		try=$((try + 1))
		if [ "$try" -ge 5 ]; then rm -rf "$lk" 2>/dev/null; mkdir "$lk" 2>/dev/null; break; fi
		sleep 1
	done
}

uci_locked_set() {
	_acquire_lock "$UCI_LOCK"
	uci set "$1" 2>/dev/null && uci commit "$CONFIG_NAME" 2>/dev/null
	local rc=$?
	rmdir "$UCI_LOCK" 2>/dev/null || true
	return "$rc"
}

log() {
	local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $1"
	if [ "$LOG_BUFFERED" -eq 1 ]; then
		LOG_BUF="${LOG_BUF}${LOG_BUF:+$NL}${msg}"
		return 0
	fi
	printf '%s\n' "$msg"
	printf '%s\n' "$msg" >> "$LOG_FILE"
}

flush_log_buf() {
	[ -z "$LOG_BUF" ] && return 0
	_acquire_lock "$LOG_LOCK"
	printf '%s\n' "$LOG_BUF"
	printf '%s\n' "$LOG_BUF" >> "$LOG_FILE"
	rmdir "$LOG_LOCK" 2>/dev/null || true
	LOG_BUF=""
}

trim_var() {
	TRIM_OUT="$1"
	while :; do case "$TRIM_OUT" in ' '*|"$TAB"*|"$CR"*|"$NL"*) TRIM_OUT="${TRIM_OUT#?}" ;; *) break ;; esac; done
	while :; do case "$TRIM_OUT" in *' '|*"$TAB"|*"$CR"|*"$NL") TRIM_OUT="${TRIM_OUT%?}" ;; *) break ;; esac; done
}

sanitize_text() {
	local maxb="${1:-0}"
	if [ "$maxb" -gt 0 ]; then
		head -c 1024 | tr -d '\000'
	else
		tr -d '\000'
	fi | LC_ALL=C awk -v m="$maxb" '
	BEGIN { for(i=1;i<=255;i++) o[sprintf("%c",i)]=i; out=""; ol=0; vb=0; ib=0 }
	{
		s=$0; if(m) { gsub(/[\r\n\t]/," ",s); if(NR>1 && ol>0 && ol<m) { out=out " "; ol++; vb++ } }
		n=length(s); i=1; if(!m) out=""
		while(i<=n && (!m || ol<m)) {
			b1=o[substr(s,i,1)]; st=0
			if((!m && b1==9) || (b1>=32 && b1<=126)) st=1
			else if(b1>=194 && b1<=223 && i+1<=n) { b2=o[substr(s,i+1,1)]; if(b2>=128&&b2<=191) st=2 }
			else if(b1>=224 && b1<=239 && i+2<=n) { b2=o[substr(s,i+1,1)]; b3=o[substr(s,i+2,1)]; if(((b1==224&&b2>=160&&b2<=191)||(b1==237&&b2>=128&&b2<=159)||(b1!=224&&b1!=237&&b2>=128&&b2<=191))&&b3>=128&&b3<=191) st=3 }
			else if(b1>=240 && b1<=244 && i+3<=n) { b2=o[substr(s,i+1,1)]; b3=o[substr(s,i+2,1)]; b4=o[substr(s,i+3,1)]; if(((b1==240&&b2>=144&&b2<=191)||(b1==244&&b2>=128&&b2<=143)||(b1>=241&&b1<=243&&b2>=128&&b2<=191))&&b3>=128&&b3<=191&&b4>=128&&b4<=191) st=4 }
			if(st>0) { if(m && ol+st>m) break; out=out substr(s,i,st); ol+=st; vb+=st; i+=st }
			else { ib++; i++ }
		}
		if(!m) print out
	}
	END { if(m) { if(ib>0 && ib*2>vb) print "[非文本或非 UTF-8 响应，已省略]"; else if(ol>0) print out } }'
}

sanitize_file_var() {
	local f="$1" maxb="${2:-200}"
	SNIP_OUT=""
	[ -s "$f" ] || return 0
	SNIP_OUT=$(sanitize_text "$maxb" < "$f")
}

truncate_utf8_var() {
	local s="$1" maxc="${2:-120}"
	if [ "${#s}" -le "$maxc" ]; then
		SNIP_OUT="$s"
		return 0
	fi
	SNIP_OUT=$(printf '%s' "$s" | sanitize_text "$maxc")
}

rotate_log() {
	[ -f "$LOG_FILE" ] || return 0
	local lc
	lc=$(wc -l < "$LOG_FILE" 2>/dev/null)
	case "$lc" in ""|*[!0-9]*) lc=0 ;; esac
	[ "$lc" -gt "$MAX_LOG_LINES" ] && tail -n 80 "$LOG_FILE" > "${LOG_FILE}.tmp.$$" 2>/dev/null && mv "${LOG_FILE}.tmp.$$" "$LOG_FILE"
	rm -f "${LOG_FILE}.tmp.$$" 2>/dev/null
}

json_esc_var() {
	ESC_OUT="$1"
	case "$ESC_OUT" in *\\*|*\"*|*"$CR"*|*"$NL"*|*"$TAB"*)
		local _s="$ESC_OUT" _r=""
		case "$_s" in *\\*) _r=""; while :; do case "$_s" in *\\*) _r="${_r}${_s%%\\*}\\\\"; _s="${_s#*\\}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		case "$_s" in *\"*) _r=""; while :; do case "$_s" in *\"*) _r="${_r}${_s%%\"*}\\\""; _s="${_s#*\"}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		case "$_s" in *"$CR"*) _r=""; while :; do case "$_s" in *"$CR"*) _r="${_r}${_s%%"$CR"*} "; _s="${_s#*"$CR"}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		case "$_s" in *"$NL"*) _r=""; while :; do case "$_s" in *"$NL"*) _r="${_r}${_s%%"$NL"*}\\n"; _s="${_s#*"$NL"}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		case "$_s" in *"$TAB"*) _r=""; while :; do case "$_s" in *"$TAB"*) _r="${_r}${_s%%"$TAB"*}\\t"; _s="${_s#*"$TAB"}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		ESC_OUT="$_s"
	;; esac
}

json_escape() {
	json_esc_var "$1"
	printf '%s' "$ESC_OUT"
}

curl_cfg_esc_var() {
	ESC_OUT="$1"
	case "$ESC_OUT" in *\\*|*\"*|*"$CR"*|*"$NL"*)
		local _s="$ESC_OUT" _r=""
		case "$_s" in *"$CR"*) _r=""; while :; do case "$_s" in *"$CR"*) _r="${_r}${_s%%"$CR"*}"; _s="${_s#*"$CR"}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		case "$_s" in *"$NL"*) _r=""; while :; do case "$_s" in *"$NL"*) _r="${_r}${_s%%"$NL"*}"; _s="${_s#*"$NL"}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		case "$_s" in *\\*) _r=""; while :; do case "$_s" in *\\*) _r="${_r}${_s%%\\*}\\\\"; _s="${_s#*\\}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		case "$_s" in *\"*) _r=""; while :; do case "$_s" in *\"*) _r="${_r}${_s%%\"*}\\\""; _s="${_s#*\"}" ;; *) _s="${_r}${_s}"; break ;; esac; done ;; esac
		ESC_OUT="$_s"
	;; esac
}

curl_cfg_escape() {
	curl_cfg_esc_var "$1"
	printf '%s' "$ESC_OUT"
}

render_webhook_template() {
	local _s="$1" _t="$2" _c="$3" _r=""
	case "$_s" in *"{{title}}"*)
		while :; do case "$_s" in *"{{title}}"*) _r="${_r}${_s%%"{{title}}"*}${_t}"; _s="${_s#*"{{title}}"}" ;; *) _s="${_r}${_s}"; break ;; esac; done
	;; esac
	case "$_s" in *"{{content}}"*)
		_r=""
		while :; do case "$_s" in *"{{content}}"*) _r="${_r}${_s%%"{{content}}"*}${_c}"; _s="${_s#*"{{content}}"}" ;; *) _s="${_r}${_s}"; break ;; esac; done
	;; esac
	printf '%s' "$_s"
}

get_rand_num() {
	local seed=""
	if [ -r /dev/urandom ] && command -v od >/dev/null 2>&1; then
		seed=$(od -An -N3 -tu4 /dev/urandom 2>/dev/null)
		set -- $seed; seed="$1"
	fi
	[ -z "$seed" ] && seed=$(awk -v s="$(($(date +%s 2>/dev/null || echo 1) + $$))" 'BEGIN{srand(s); print int(rand()*900000)+100000}')
	echo "$seed"
}

get_random_delay() {
	case "$1" in ""|*[!0-9]*) echo 0; return ;; esac
	[ "$1" -le 0 ] && { echo 0; return; }
	echo $(( $(get_rand_num) % $1 ))
}

_replace_all_var() {
	local _s="$1" _p="$2" _v="$3" _r=""
	while :; do
		case "$_s" in
			*"$_p"*) _r="${_r}${_s%%"$_p"*}${_v}"; _s="${_s#*"$_p"}" ;;
			*) EXP_OUT="${_r}${_s}"; break ;;
		esac
	done
}

expand_vars_var() {
	EXP_OUT="$1"
	case "$EXP_OUT" in
		*"{{timestamp}}"*|*"{{timestamp_ms}}"*|*"{{date}}"*|*"{{ymd}}"*|*"{{rand}}"*|*"{{token}}"*) ;;
		*) return 0 ;;
	esac
	local _tk="$2" _ts="" _dt="" _ymd="" _rn=""
	case "$EXP_OUT" in *"{{timestamp}}"*|*"{{timestamp_ms}}"*|*"{{date}}"*|*"{{ymd}}"*)
		if [ -n "$_EV_TS" ]; then
			_ts="$_EV_TS"; _dt="$_EV_DT"; _ymd="$_EV_YMD"
		else
			read -r _ts _dt _ymd <<EOF
$(date '+%s %Y-%m-%d %Y%m%d')
EOF
		fi
	;; esac
	case "$EXP_OUT" in *"{{timestamp}}"*) _replace_all_var "$EXP_OUT" "{{timestamp}}" "$_ts" ;; esac
	case "$EXP_OUT" in *"{{timestamp_ms}}"*) _replace_all_var "$EXP_OUT" "{{timestamp_ms}}" "${_ts}000" ;; esac
	case "$EXP_OUT" in *"{{date}}"*) _replace_all_var "$EXP_OUT" "{{date}}" "$_dt" ;; esac
	case "$EXP_OUT" in *"{{ymd}}"*) _replace_all_var "$EXP_OUT" "{{ymd}}" "$_ymd" ;; esac
	case "$EXP_OUT" in *"{{rand}}"*) _rn=$(( $(get_rand_num) % 900000 + 100000 )); _replace_all_var "$EXP_OUT" "{{rand}}" "$_rn" ;; esac
	case "$EXP_OUT" in *"{{token}}"*) _replace_all_var "$EXP_OUT" "{{token}}" "$_tk" ;; esac
}

expand_vars() {
	expand_vars_var "$1" "$2"
	printf '%s' "$EXP_OUT"
}

_clean_pipe_field() {
	local _s="$1" _r=""
	case "$_s" in *"|"*)
		while :; do case "$_s" in *"|"*) _r="${_r}${_s%%"|"*}/"; _s="${_s#*"|"}" ;; *) _s="${_r}${_s}"; break ;; esac; done
	;; esac
	case "$_s" in *"$CR"*|*"$NL"*)
		_r=""; while :; do case "$_s" in *"$CR"*) _r="${_r}${_s%%"$CR"*} "; _s="${_s#*"$CR"}" ;; *) _s="${_r}${_s}"; break ;; esac; done
		_r=""; while :; do case "$_s" in *"$NL"*) _r="${_r}${_s%%"$NL"*} "; _s="${_s#*"$NL"}" ;; *) _s="${_r}${_s}"; break ;; esac; done
	;; esac
	PIPE_OUT="$_s"
}

update_task_status() {
	local section="$1" status="$2" dur="${3:-0}" snip="${4:-}" now tmp="${STATUS_FILE}.tmp.$$_${section}" prev=0 _k _v _t _sk _du _sn
	now=$(date "+%m-%d %H:%M")
	case "$dur" in ""|*[!0-9]*) dur=0 ;; esac
	if [ -n "$snip" ]; then
		truncate_utf8_var "$snip" 100
		_clean_pipe_field "$SNIP_OUT"
		snip="$PIPE_OUT"
	fi
	_acquire_lock "$STATUS_LOCK"
	{
		if [ -f "$STATUS_FILE" ]; then
			while IFS='|' read -r _k _v _t _sk _du _sn || [ -n "$_k" ]; do
				[ -z "$_k" ] && continue
				if [ "$_k" = "$section" ]; then
					prev="${_sk:-0}"
				else
					printf '%s|%s|%s|%s|%s|%s\n' "$_k" "$_v" "$_t" "${_sk:-0}" "${_du:-0}" "$_sn"
				fi
			done < "$STATUS_FILE"
		fi
		case "$prev" in ""|*[!0-9]*) prev=0 ;; esac
		LAST_FAIL_STREAK=0
		[ "$status" != "ok" ] && LAST_FAIL_STREAK=$(( prev + 1 ))
		printf '%s|%s|%s|%s|%s|%s\n' "$section" "$status" "$now" "$LAST_FAIL_STREAK" "$dur" "$snip"
	} > "$tmp"
	mv "$tmp" "$STATUS_FILE" 2>/dev/null || rm -f "$tmp"
	rmdir "$STATUS_LOCK" 2>/dev/null || true
}

match_keywords() {
	local file="$1" pattern="$2" use_regex="${3:-0}"
	[ ! -f "$file" ] || [ -z "$pattern" ] && return 1
	if [ "$use_regex" = "1" ]; then
		grep -qE -- "$pattern" "$file" 2>/dev/null
		return $?
	fi
	local old_ifs="$IFS" kw
	set --
	set -f
	IFS='|'
	for kw in $pattern; do
		IFS="$old_ifs"
		trim_var "$kw"
		[ -n "$TRIM_OUT" ] && set -- "$@" -e "$TRIM_OUT"
		IFS='|'
	done
	IFS="$old_ifs"
	set +f
	[ "$#" -eq 0 ] && return 1
	grep -qF "$@" -- "$file" 2>/dev/null
}

load_notify_cfg() {
	config_get N_TYPE global notify_type "none"
	config_get N_TOKEN global notify_token ""
	config_get N_SECRET global notify_secret ""
	config_get N_URL global notify_url ""
	config_get N_TMPL global notify_template ""
	config_get GLOBAL_PROXY global global_proxy ""
}

notify_http_post() {
	local url="$1" ctype="$2" payload="$3" hdr="$4" proxy="$5"
	local base="/tmp/autosign_notify.$$" ec=0 hc="" snip=""
	if [ -z "$HAS_CURL" ]; then HAS_CURL=0; command -v curl >/dev/null 2>&1 && HAS_CURL=1; fi
	if [ "$HAS_CURL" -eq 1 ]; then
		{
			printf 'silent\nshow-error\ninsecure\nmax-time = 15\nrequest = "POST"\n'
			if [ -n "$ctype" ]; then curl_cfg_esc_var "$ctype"; printf 'header = "Content-Type: %s"\n' "$ESC_OUT"; fi
			if [ -n "$hdr" ]; then curl_cfg_esc_var "$hdr"; printf 'header = "%s"\n' "$ESC_OUT"; fi
			if [ -n "$proxy" ]; then curl_cfg_esc_var "$proxy"; printf 'proxy = "%s"\n' "$ESC_OUT"; fi
			curl_cfg_esc_var "$url"; printf 'url = "%s"\n' "$ESC_OUT"
		} > "${base}.cfg"
		printf '%s' "$payload" > "${base}.body"
		hc=$(curl -K "${base}.cfg" --data-binary "@${base}.body" -o "${base}.resp" -w '%{http_code}' 2>"${base}.err")
		ec=$?
	else
		wget -q -O "${base}.resp" --no-check-certificate --timeout=15 ${ctype:+--header "Content-Type: $ctype"} ${hdr:+--header "$hdr"} --post-data "$payload" "$url" 2>"${base}.err"
		ec=$?; [ "$ec" -eq 0 ] && hc=200 || hc=000
	fi
	if [ "$ec" -ne 0 ] && [ -s "${base}.err" ]; then sanitize_file_var "${base}.err" 180; snip="$SNIP_OUT"
	elif [ -s "${base}.resp" ]; then sanitize_file_var "${base}.resp" 180; snip="$SNIP_OUT"; fi
	rm -f "${base}"*
	case "$hc" in [0-9][0-9][0-9]) [ "$ec" -eq 0 ] && [ "$hc" -ge 200 ] && [ "$hc" -lt 400 ] && return 0 ;; esac
	log "通知推送失败 (exit=$ec, HTTP=$hc${snip:+, $snip})"
	return 1
}

send_notify() {
	local title="$1" content="$2"
	[ -z "$N_TYPE" ] || [ "$N_TYPE" = "none" ] && return 0
	log "发送通知 ($N_TYPE)"

	local full="${title}${NL}${NL}${content}"
	local jt jc jtk jf js
	json_esc_var "$title"; jt="$ESC_OUT"
	json_esc_var "$content"; jc="$ESC_OUT"
	json_esc_var "$N_TOKEN"; jtk="$ESC_OUT"
	json_esc_var "$full"; jf="$ESC_OUT"
	local cu="${N_URL%/}" target=""

	case "$N_TYPE" in
		pushplus)
			[ -z "$N_TOKEN" ] && { log "PushPlus 未配置 Token"; return 1; }
			notify_http_post "http://www.pushplus.plus/send" "application/json" "{\"token\":\"$jtk\",\"title\":\"$jt\",\"content\":\"$jc\",\"template\":\"txt\"}" ;;
		serverchan)
			[ -z "$N_TOKEN" ] && { log "Server酱 未配置 SendKey"; return 1; }
			notify_http_post "https://sctapi.ftqq.com/${N_TOKEN}.send" "application/json" "{\"title\":\"$jt\",\"desp\":\"$jc\"}" ;;
		telegram)
			[ -z "$N_TOKEN" ] || [ -z "$N_SECRET" ] && { log "Telegram 未配置 Token 或 Chat ID"; return 1; }
			local tgp=""; [ -z "$cu" ] && [ -n "$GLOBAL_PROXY" ] && tgp="$GLOBAL_PROXY"
			json_esc_var "$N_SECRET"; js="$ESC_OUT"
			notify_http_post "${cu:-https://api.telegram.org}/bot${N_TOKEN}/sendMessage" "application/json" "{\"chat_id\":\"$js\",\"text\":\"$jf\"}" "" "$tgp" ;;
		bark)
			[ -z "$N_TOKEN" ] && { log "Bark 未配置 Device Key"; return 1; }
			notify_http_post "${cu:-https://api.day.app}/${N_TOKEN}/" "application/json" "{\"title\":\"$jt\",\"body\":\"$jc\"}" ;;
		wecom)
			target="${N_TOKEN:-$N_URL}"; [ -z "$target" ] && { log "企业微信未配置 Webhook"; return 1; }
			notify_http_post "$target" "application/json" "{\"msgtype\":\"text\",\"text\":{\"content\":\"$jf\"}}" ;;
		dingtalk)
			target="${N_TOKEN:-$N_URL}"; [ -z "$target" ] && { log "钉钉未配置 Webhook"; return 1; }
			if [ -n "$N_SECRET" ]; then
				if command -v openssl >/dev/null 2>&1; then
					local ts="$(date +%s)000" s_enc
					s_enc=$(printf '%s\n%s' "$ts" "$N_SECRET" | openssl dgst -sha256 -hmac "$N_SECRET" -binary 2>/dev/null | openssl base64 -A 2>/dev/null | sed 's/+/%2B/g; s/\//%2F/g; s/=/%3D/g')
					case "$target" in *\?*) target="${target}&timestamp=${ts}&sign=${s_enc}" ;; *) target="${target}?timestamp=${ts}&sign=${s_enc}" ;; esac
				else
					log "警告: 未检测到 openssl，钉钉加签已跳过"
				fi
			fi
			notify_http_post "$target" "application/json" "{\"msgtype\":\"text\",\"text\":{\"content\":\"$jf\"}}" ;;
		feishu)
			target="${N_TOKEN:-$N_URL}"; [ -z "$target" ] && { log "飞书未配置 Webhook"; return 1; }
			notify_http_post "$target" "application/json" "{\"msgtype\":\"text\",\"content\":{\"text\":\"$jf\"}}" ;;
		gotify)
			[ -z "$cu" ] || [ -z "$N_TOKEN" ] && { log "Gotify 未配置地址或 Token"; return 1; }
			notify_http_post "${cu}/message?token=${N_TOKEN}" "application/json" "{\"title\":\"$jt\",\"message\":\"$jc\",\"priority\":5}" ;;
		ntfy)
			if [ -n "$cu" ] && [ -n "$N_TOKEN" ]; then target="${cu}/${N_TOKEN}"
			elif [ -n "$N_TOKEN" ]; then case "$N_TOKEN" in http://*|https://*) target="$N_TOKEN" ;; *) target="https://ntfy.sh/${N_TOKEN}" ;; esac
			else target="$cu"; fi
			[ -z "$target" ] && { log "Ntfy 未配置主题或地址"; return 1; }
			notify_http_post "$target" "text/plain; charset=utf-8" "$full" "${N_SECRET:+Authorization: Bearer $N_SECRET}" ;;
		webhook)
			target="${N_URL:-$N_TOKEN}"; [ -z "$target" ] && { log "Webhook 未配置地址"; return 1; }
			local wp="{\"title\":\"$jt\",\"message\":\"$jc\"}"
			[ -n "$N_TMPL" ] && wp=$(render_webhook_template "$N_TMPL" "$jt" "$jc")
			notify_http_post "$target" "application/json" "$wp" ;;
		*) log "未知推送渠道: $N_TYPE"; return 1 ;;
	esac
}

resolve_proxy() {
	case "$1" in direct) echo "" ;; custom) echo "$2" ;; *) echo "$3" ;; esac
}

extract_token_from_file() {
	[ ! -s "$1" ] || [ -z "$2" ] && return 1
	local tok="" pat="$2"
	case "$pat" in *"("*")"*)
		local ep="" _s="$pat"
		while :; do case "$_s" in */*) ep="${ep}${_s%%/*}\\/"; _s="${_s#*/}" ;; *) ep="${ep}${_s}"; break ;; esac; done
		tok=$(sed -nE "s/.*${ep}.*/\1/p" "$1" 2>/dev/null | head -n 1)
	;; esac
	[ -z "$tok" ] && tok=$(grep -oE -- "$pat" "$1" 2>/dev/null | head -n 1)
	tok="${tok%"$CR"}"
	[ -n "$tok" ] && printf '%s' "$tok"
}

merge_set_cookies() {
	[ ! -s "$2" ] && return 1
	OLD_C="$1" awk '
	BEGIN {
		n=split(ENVIRON["OLD_C"],a,/;[ \t]*/); ol=0
		for(i=1;i<=n;i++){ p=a[i]; gsub(/^[ \t]+|[ \t]+$/,"",p); q=index(p,"="); if(q>1){ k=substr(p,1,q-1); v=substr(p,q+1); if(!(k in s)){o[++ol]=k;s[k]=1} kv[k]=v } }
		ch=0
	}
	tolower($0) ~ /^set-cookie:[ \t]*/ {
		l=$0; sub(/^[^:]*:[ \t]*/,"",l); sub(/\r$/,"",l); sub(/;.*$/,"",l)
		q=index(l,"=")
		if(q>1){ k=substr(l,1,q-1); v=substr(l,q+1); if(v!=""&&v!="deleted"){ if(!(k in s)){o[++ol]=k;s[k]=1;ch=1} else if(kv[k]!=v) ch=1; kv[k]=v } }
	}
	END {
		if(!ch) exit 2
		for(i=1;i<=ol;i++) printf "%s%s=%s", (i>1?"; ":""), o[i], kv[o[i]]
	}' "$2" 2>/dev/null
}

execute_http_task() {
	local task_id="$1" name="$2" raw_url="$3" method="${4:-GET}" raw_headers="$5" raw_cookie="$6" raw_data="$7"
	local match_kw="$8" fail_kw="$9" match_re="${10}" proxy="${11}" retries="${12:-1}" interval="${13:-10}"
	local pre_url="${14}" pre_method="${15:-GET}" pre_data="${16}" pre_regex="${17}" auto_ck="${18:-0}" res_regex="${19}"

	LAST_SNIPPET=""
	[ -z "$raw_url" ] && { log "[$name] 未填写请求 URL，跳过"; return 1; }
	if [ -z "$HAS_CURL" ]; then HAS_CURL=0; command -v curl >/dev/null 2>&1 && HAS_CURL=1; fi
	if [ -z "$HAS_GZIP" ]; then HAS_GZIP=0; command -v gzip >/dev/null 2>&1 && HAS_GZIP=1; fi

	local attempt=1 status_code=1
	while [ "$attempt" -le "$retries" ]; do
		log "[$name] 发送请求 ($attempt/$retries)${proxy:+ [代理]}"
		local base="/tmp/autosign_req.$$_${task_id}" tok="" use_jar=0 ec=0 hc=""
		_EV_TS=""; _EV_DT=""; _EV_YMD=""
		case "${pre_url}${pre_data}${raw_url}${raw_headers}${raw_cookie}${raw_data}" in
			*"{{timestamp}}"*|*"{{timestamp_ms}}"*|*"{{date}}"*|*"{{ymd}}"*)
				read -r _EV_TS _EV_DT _EV_YMD <<EOF
$(date '+%s %Y-%m-%d %Y%m%d')
EOF
			;;
		esac

		if [ -n "$pre_url" ] && [ "$HAS_CURL" -eq 1 ]; then
			local epu epc epd pc pec
			expand_vars_var "$pre_url" ""; epu="$EXP_OUT"
			expand_vars_var "$raw_cookie" ""; epc="$EXP_OUT"
			expand_vars_var "$pre_data" ""; epd="$EXP_OUT"
			{
				curl_cfg_esc_var "$pre_method"; printf 'silent\nshow-error\ninsecure\nlocation\nmax-time = 20\nrequest = "%s"\n' "$ESC_OUT"
				curl_cfg_esc_var "${base}.jar"; printf 'cookie-jar = "%s"\n' "$ESC_OUT"
				if [ -n "$proxy" ]; then curl_cfg_esc_var "$proxy"; printf 'proxy = "%s"\n' "$ESC_OUT"; fi
				if [ -n "$epc" ]; then curl_cfg_esc_var "$epc"; printf 'header = "Cookie: %s"\n' "$ESC_OUT"; fi
				if [ -n "$raw_headers" ]; then
					local oifs="$IFS" ph
					set -f; IFS="$NL"
					for ph in $raw_headers; do
						ph="${ph%"$CR"}"
						case "$ph" in [Uu][Ss][Ee][Rr]-[Aa][Gg][Ee][Nn][Tt]:*|[Rr][Ee][Ff][Ee][Rr][Ee][Rr]:*)
							curl_cfg_esc_var "$ph"; printf 'header = "%s"\n' "$ESC_OUT" ;;
						esac
					done
					IFS="$oifs"; set +f
				fi
				if [ "$pre_method" = "POST" ] && [ -n "$epd" ]; then
					case "$epd" in \{*|\[*) printf 'header = "Content-Type: application/json"\n' ;; esac
				fi
				curl_cfg_esc_var "$epu"; printf 'url = "%s"\n' "$ESC_OUT"
			} > "${base}.pre.cfg"
			if [ "$pre_method" = "POST" ] && [ -n "$epd" ]; then
				printf '%s' "$epd" > "${base}.pre.body"
				pc=$(curl -K "${base}.pre.cfg" --data-binary "@${base}.pre.body" -o "${base}.pre.resp" -w '%{http_code}' 2>"${base}.err")
				pec=$?
			else
				pc=$(curl -K "${base}.pre.cfg" -o "${base}.pre.resp" -w '%{http_code}' 2>"${base}.err")
				pec=$?
			fi
			if [ "$pec" -eq 0 ] && [ -s "${base}.pre.resp" ]; then
				[ -s "${base}.jar" ] && use_jar=1
				[ "$HAS_GZIP" -eq 1 ] && gzip -t "${base}.pre.resp" 2>/dev/null && gzip -dc "${base}.pre.resp" > "${base}.pre.dec" 2>/dev/null && mv "${base}.pre.dec" "${base}.pre.resp"
				if [ -n "$pre_regex" ]; then
					tok=$(extract_token_from_file "${base}.pre.resp" "$pre_regex")
					[ -n "$tok" ] && log "[$name] 前置请求成功 (HTTP $pc)，已提取 token" || log "[$name] 警告: 前置请求 (HTTP $pc) 未匹配到 token"
				else
					log "[$name] 前置请求完成 (HTTP $pc)"
				fi
			else
				log "[$name] 警告: 前置请求失败 (HTTP $pc)"
			fi
		fi

		local url headers cookie data
		expand_vars_var "$raw_url" "$tok"; url="$EXP_OUT"
		expand_vars_var "$raw_headers" "$tok"; headers="$EXP_OUT"
		expand_vars_var "$raw_cookie" "$tok"; cookie="$EXP_OUT"
		expand_vars_var "$raw_data" "$tok"; data="$EXP_OUT"

		if [ "$HAS_CURL" -eq 1 ]; then
			{
				curl_cfg_esc_var "$method"; printf 'silent\nshow-error\ninsecure\nlocation\nmax-time = 30\nrequest = "%s"\n' "$ESC_OUT"
				if [ "$auto_ck" = "1" ]; then curl_cfg_esc_var "${base}.hdr"; printf 'dump-header = "%s"\n' "$ESC_OUT"; fi
				if [ -n "$proxy" ]; then curl_cfg_esc_var "$proxy"; printf 'proxy = "%s"\n' "$ESC_OUT"; fi
				if [ "$use_jar" -eq 1 ]; then curl_cfg_esc_var "${base}.jar"; printf 'cookie = "%s"\n' "$ESC_OUT"; fi
				if [ -n "$cookie" ]; then curl_cfg_esc_var "$cookie"; printf 'header = "Cookie: %s"\n' "$ESC_OUT"; fi
				if [ -n "$headers" ]; then
					local oifs="$IFS" h
					set -f; IFS="$NL"
					for h in $headers; do
						h="${h%"$CR"}"
						[ -z "$h" ] && continue
						case "$h" in [Aa][Cc][Cc][Ee][Pp][Tt]-[Ee][Nn][Cc][Oo][Dd][Ii][Nn][Gg]:*) continue ;; esac
						curl_cfg_esc_var "$h"; printf 'header = "%s"\n' "$ESC_OUT"
					done
					IFS="$oifs"; set +f
				fi
				curl_cfg_esc_var "$url"; printf 'url = "%s"\n' "$ESC_OUT"
			} > "${base}.cfg"

			case "$method" in
				POST|PUT|PATCH|DELETE)
					if [ -n "$data" ]; then
						printf '%s' "$data" > "${base}.body"
						hc=$(curl -K "${base}.cfg" --data-binary "@${base}.body" -o "${base}.resp" -w '%{http_code}' 2>"${base}.err")
					else
						hc=$(curl -K "${base}.cfg" -o "${base}.resp" -w '%{http_code}' 2>"${base}.err")
					fi ;;
				*) hc=$(curl -K "${base}.cfg" -o "${base}.resp" -w '%{http_code}' 2>"${base}.err") ;;
			esac
			ec=$?
		else
			set -- -q -O "${base}.resp" --no-check-certificate --timeout=30
			[ -n "$cookie" ] && set -- "$@" --header "Cookie: $cookie"
			if [ -n "$headers" ]; then
				local oifs="$IFS" h
				set -f; IFS="$NL"
				for h in $headers; do
					h="${h%"$CR"}"
					[ -z "$h" ] && continue
					case "$h" in [Aa][Cc][Cc][Ee][Pp][Tt]-[Ee][Nn][Cc][Oo][Dd][Ii][Nn][Gg]:*) continue ;; esac
					set -- "$@" --header "$h"
				done
				IFS="$oifs"; set +f
			fi
			case "$method" in POST|PUT|PATCH|DELETE) [ -n "$data" ] && set -- "$@" --post-data "$data" ;; esac
			wget "$@" "$url" 2>"${base}.err"
			ec=$?; [ "$ec" -eq 0 ] && hc=200 || hc=000
		fi

		[ "$ec" -eq 0 ] && [ -s "${base}.resp" ] && [ "$HAS_GZIP" -eq 1 ] && gzip -t "${base}.resp" 2>/dev/null && gzip -dc "${base}.resp" > "${base}.dec" 2>/dev/null && mv "${base}.dec" "${base}.resp"

		local mf="${base}.resp" snip="" extracted=""
		if [ "$ec" -ne 0 ] && [ -s "${base}.err" ]; then
			sanitize_file_var "${base}.err" 200; snip="$SNIP_OUT"
		elif [ -s "${base}.resp" ]; then
			if command -v iconv >/dev/null 2>&1 && head -c 512 "${base}.resp" 2>/dev/null | grep -qiE '(encoding|charset)=["'\'']?gb(k|2312|18030)'; then
				iconv -f GB18030 -t UTF-8//IGNORE "${base}.resp" > "${base}.utf8" 2>/dev/null && [ -s "${base}.utf8" ] && { mf="${base}.utf8"; sanitize_file_var "${base}.utf8" 200; snip="$SNIP_OUT"; }
			fi
			[ -z "$snip" ] && { sanitize_file_var "${base}.resp" 200; snip="$SNIP_OUT"; }
			if [ -n "$res_regex" ] && [ -s "$mf" ]; then
				extracted=$(extract_token_from_file "$mf" "$res_regex")
				[ -n "$extracted" ] && { truncate_utf8_var "$extracted" 120; snip="$SNIP_OUT"; }
			fi
		fi
		LAST_SNIPPET="$snip"

		if [ "$ec" -eq 0 ] && [ -n "$hc" ]; then
			if [ -n "$fail_kw" ] && match_keywords "$mf" "$fail_kw" "$match_re"; then
				log "[$name] 命中失效关键词，疑似 Cookie 已过期 (HTTP $hc)"
				[ -n "$snip" ] && log "[$name] 响应: $snip"
				rm -f "${base}"*; status_code=2; break
			fi
			local matched=1 hc_ok=0
			[ -n "$match_kw" ] && { match_keywords "$mf" "$match_kw" "$match_re" || matched=0; }
			case "$hc" in [0-9][0-9][0-9]) [ "$hc" -ge 200 ] && [ "$hc" -lt 400 ] && hc_ok=1 ;; esac
			if [ "$hc_ok" -eq 1 ] && [ "$matched" -eq 1 ]; then
				log "[$name] 成功 (HTTP $hc)"
				[ -n "$snip" ] && log "[$name] 响应: $snip"
				if [ "$auto_ck" = "1" ] && [ -s "${base}.hdr" ]; then
					local mck mrc
					mck=$(merge_set_cookies "$raw_cookie" "${base}.hdr")
					mrc=$?
					if [ "$mrc" -eq 0 ] && [ -n "$mck" ]; then
						uci_locked_set "${CONFIG_NAME}.${task_id}.cookie=${mck}"
						log "[$name] 已自动合并服务端返回的 Set-Cookie 并保存"
					fi
				fi
				rm -f "${base}"*; status_code=0; break
			else
				log "[$name] 校验未通过 (HTTP $hc, 关键词匹配=$matched)"
				[ -n "$snip" ] && log "[$name] 响应: $snip"
			fi
		else
			log "[$name] 请求异常 (exit=$ec, HTTP=$hc)"
			[ -n "$snip" ] && log "[$name] 错误: $snip"
		fi

		rm -f "${base}"*
		[ "$attempt" -lt "$retries" ] && { log "[$name] $interval 秒后重试"; sleep "$interval"; }
		attempt=$((attempt + 1))
	done
	return "$status_code"
}

execute_script_task() {
	local id="$1" name="$2" mode="$3" body="$4" out ec
	LAST_SNIPPET=""
	[ -z "$body" ] && { log "[$name] 未填写脚本内容，跳过"; return 1; }
	if [ "$mode" = "inline" ]; then
		local ts="/tmp/autosign_inline_${id}.$$.sh"
		printf '%s\n' "$body" | tr -d '\r' > "$ts"; chmod 700 "$ts" 2>/dev/null
		log "[$name] 执行在线脚本"
		out=$(sh "$ts" 2>&1); ec=$?
		rm -f "$ts"
	else
		log "[$name] 执行脚本"
		out=$(sh -c "$body" 2>&1); ec=$?
	fi
	local os=""
	if [ -n "$out" ]; then
		os=$(printf '%s' "$out" | sanitize_text 500)
		truncate_utf8_var "$os" 160; LAST_SNIPPET="$SNIP_OUT"
	fi
	if [ "$ec" -eq 0 ]; then
		log "[$name] 脚本执行成功"; [ -n "$os" ] && log "[$name] 输出: $os"; return 0
	else
		log "[$name] 脚本执行失败 (exit=$ec)"; [ -n "$os" ] && log "[$name] 输出: $os"; return 1
	fi
}

run_task() {
	local s="$1" force="$2" en name type url method pm pu pre_u pre_m pre_d pre_r ack hdr ck data mkw fkw mre rre mute scmd scont pxy
	config_get_bool en "$s" enabled 0
	[ "$force" != "1" ] && [ "$en" -ne 1 ] && return 0

	config_get name "$s" name "$s"; config_get type "$s" type "http"
	config_get url "$s" url ""; config_get method "$s" method "GET"
	config_get pm "$s" proxy_mode "global"; config_get pu "$s" proxy_url ""
	config_get pre_u "$s" pre_url ""; config_get pre_m "$s" pre_method "GET"
	config_get pre_d "$s" pre_data ""; config_get pre_r "$s" pre_regex ""
	config_get_bool ack "$s" auto_update_cookie 0
	config_get hdr "$s" headers ""; config_get ck "$s" cookie ""; config_get data "$s" data ""
	config_get mkw "$s" match_keyword ""; config_get fkw "$s" fail_keyword ""
	config_get_bool mre "$s" match_regex 0
	config_get rre "$s" result_regex ""
	config_get_bool mute "$s" notify_mute 0
	config_get scmd "$s" script_cmd ""; config_get scont "$s" script_content ""

	TOTAL_TASKS=$((TOTAL_TASKS + 1)); LAST_SNIPPET=""; LAST_FAIL_STREAK=0; LAST_TASK_MUTE="$mute"
	local t_start t_end dur res=0
	t_start=$(date +%s 2>/dev/null || echo 0)
	if [ "$type" = "http" ]; then
		case "$pm" in direct) pxy="" ;; custom) pxy="$pu" ;; *) pxy="$GLOBAL_PROXY" ;; esac
		execute_http_task "$s" "$name" "$url" "$method" "$hdr" "$ck" "$data" "$mkw" "$fkw" "$mre" \
			"$pxy" "$RETRY_COUNT" "$RETRY_INTERVAL" "$pre_u" "$pre_m" "$pre_d" "$pre_r" "$ack" "$rre"
		res=$?
	elif [ "$type" = "script" ]; then
		execute_script_task "$s" "$name" "script" "$scmd"; res=$?
	elif [ "$type" = "inline" ]; then
		execute_script_task "$s" "$name" "inline" "$scont"; res=$?
	fi
	t_end=$(date +%s 2>/dev/null || echo 0)
	dur=$((t_end - t_start)); [ "$dur" -lt 0 ] && dur=0

	local rnote=""
	if [ "$NOTIFY_INCLUDE_RESP" = "1" ] && [ -n "$LAST_SNIPPET" ]; then
		truncate_utf8_var "$LAST_SNIPPET" 120
		rnote=" | $SNIP_OUT"
	fi

	if [ "$res" -eq 0 ]; then
		SUCCESS_TASKS=$((SUCCESS_TASKS + 1)); update_task_status "$s" "ok" "$dur" "$LAST_SNIPPET"
		[ "$mute" -ne 1 ] && NOTIFY_ACTIVE=$((NOTIFY_ACTIVE + 1))
		SUMMARY_MSG="${SUMMARY_MSG}${NL}- ${name}: 成功 (${dur}s)${rnote}"
	else
		FAILED_TASKS=$((FAILED_TASKS + 1)); NOTIFY_ACTIVE=$((NOTIFY_ACTIVE + 1))
		local fl="失败"
		if [ "$res" -eq 2 ]; then EXPIRED_TASKS=$((EXPIRED_TASKS + 1)); update_task_status "$s" "expired" "$dur" "$LAST_SNIPPET"; fl="失败 (疑似 Cookie 已失效)"
		else update_task_status "$s" "fail" "$dur" "$LAST_SNIPPET"; fi
		local fn=""
		if [ "$IS_FORCE_MODE" != "1" ] && [ "$MAX_FAIL_DISABLE" -gt 0 ] && [ "$LAST_FAIL_STREAK" -ge "$MAX_FAIL_DISABLE" ]; then
			uci_locked_set "${CONFIG_NAME}.${s}.enabled=0"
			NEED_CRON_RELOAD=1; fn=" [连续失败 ${LAST_FAIL_STREAK} 次，已自动暂停]"
			log "[$name] 连续失败 ${LAST_FAIL_STREAK} 次，已触发熔断自动暂停"
		fi
		SUMMARY_MSG="${SUMMARY_MSG}${NL}- ${name}: ${fl} (${dur}s)${fn}${rnote}"
	fi
	[ "$LOG_BUFFERED" -eq 1 ] && flush_log_buf
}

_collect_enabled() {
	local en
	config_get_bool en "$1" enabled 0
	[ "$en" -eq 1 ] && ENABLED_LIST="${ENABLED_LIST}${ENABLED_LIST:+ }$1"
}

do_run() {
	local target="${1:-all}" force="$2"
	[ "$target" = "force" ] && { target="all"; force="force"; }
	rotate_log; config_load "$CONFIG_NAME"; load_notify_cfg

	local gen rdelay nof cfg_jobs
	config_get_bool gen global enabled 0; config_get rdelay global random_delay 0
	config_get RETRY_COUNT global retry_count 3; config_get RETRY_INTERVAL global retry_interval 60
	config_get MAX_FAIL_DISABLE global max_fail_disable 0
	config_get cfg_jobs global max_jobs 4
	config_get_bool nof global notify_on_fail 0; config_get_bool NOTIFY_INCLUDE_RESP global notify_include_resp 1
	case "$rdelay" in ""|*[!0-9]*) rdelay=0 ;; esac
	case "$RETRY_COUNT" in ""|*[!0-9]*|0) RETRY_COUNT=1 ;; esac
	case "$RETRY_INTERVAL" in ""|*[!0-9]*) RETRY_INTERVAL=60 ;; esac
	case "$MAX_FAIL_DISABLE" in ""|*[!0-9]*) MAX_FAIL_DISABLE=0 ;; esac
	case "$cfg_jobs" in [1-8]) MAX_JOBS="$cfg_jobs" ;; *) MAX_JOBS=4 ;; esac

	[ "$force" != "force" ] && [ "$gen" -ne 1 ] && { log "总开关未启用，跳过本次执行"; exit 0; }
	IS_FORCE_MODE=0; [ "$force" = "force" ] && { IS_FORCE_MODE=1; RETRY_COUNT=1; }
	TOTAL_TASKS=0; SUCCESS_TASKS=0; FAILED_TASKS=0; EXPIRED_TASKS=0; NEED_CRON_RELOAD=0; NOTIFY_ACTIVE=0; LAST_TASK_MUTE=0; SUMMARY_MSG=""

	printf '%s\n' "$$" > "$RUN_PID_FILE" 2>/dev/null

	if [ "$target" != "all" ]; then
		local tname ttype
		config_get tname "$target" name ""; config_get ttype "$target" type ""
		[ -z "$tname" ] && [ -z "$ttype" ] && { log "任务 [$target] 不存在，请先保存并应用配置"; exit 1; }
		tname="${tname:-$target}"
		log "开始执行任务 [$tname]"
		[ "$IS_FORCE_MODE" != "1" ] && [ "$rdelay" -gt 0 ] && { local d; d=$(get_random_delay "$rdelay"); log "[$tname] 随机延迟 $d 秒"; sleep "$d"; }
		run_task "$target" "$IS_FORCE_MODE"
		if [ "$TOTAL_TASKS" -eq 0 ]; then log "[$tname] 任务未启用"
		else
			local ss="失败"; [ "$SUCCESS_TASKS" -gt 0 ] && ss="成功"; [ "$EXPIRED_TASKS" -gt 0 ] && ss="Cookie 失效"
			log "任务 [$tname] 结束: $ss"
			if [ "$FAILED_TASKS" -gt 0 ] || { [ "$nof" -ne 1 ] && [ "$LAST_TASK_MUTE" -ne 1 ]; }; then
				send_notify "OpenWrt 签到: $tname ($ss)" "任务 $tname 执行结束: $ss${SUMMARY_MSG}"
			fi
		fi
	else
		log "开始执行全部任务 (并发=$MAX_JOBS)"
		[ "$IS_FORCE_MODE" != "1" ] && [ "$rdelay" -gt 0 ] && { local d; d=$(get_random_delay "$rdelay"); log "随机延迟 $d 秒"; sleep "$d"; }
		ENABLED_LIST=""
		config_foreach _collect_enabled task
		set -- $ENABLED_LIST
		local tid
		if [ "$#" -le 1 ] || [ "$MAX_JOBS" -le 1 ]; then
			for tid in $ENABLED_LIST; do run_task "$tid" 0; done
		else
			local idx=0 active=0 rf
			for tid in $ENABLED_LIST; do
				idx=$((idx + 1))
				rf="/tmp/autosign_job.$$.${idx}"
				(
					LOG_BUFFERED=1; LOG_BUF=""
					TOTAL_TASKS=0; SUCCESS_TASKS=0; FAILED_TASKS=0; EXPIRED_TASKS=0; NEED_CRON_RELOAD=0; NOTIFY_ACTIVE=0; SUMMARY_MSG=""
					run_task "$tid" 0
					printf '%s|%s|%s|%s|%s|%s\n%s\n' "$TOTAL_TASKS" "$SUCCESS_TASKS" "$FAILED_TASKS" "$EXPIRED_TASKS" "$NEED_CRON_RELOAD" "$NOTIFY_ACTIVE" "${SUMMARY_MSG#"$NL"}" > "$rf"
				) &
				active=$((active + 1))
				if [ "$active" -ge "$MAX_JOBS" ]; then
					wait
					active=0
				fi
			done
			[ "$active" -gt 0 ] && wait
			local i=1 jt js jf je jr jn jline
			while [ "$i" -le "$idx" ]; do
				rf="/tmp/autosign_job.$$.${i}"
				if [ -f "$rf" ]; then
					{
						IFS='|' read -r jt js jf je jr jn
						TOTAL_TASKS=$((TOTAL_TASKS + ${jt:-0}))
						SUCCESS_TASKS=$((SUCCESS_TASKS + ${js:-0}))
						FAILED_TASKS=$((FAILED_TASKS + ${jf:-0}))
						EXPIRED_TASKS=$((EXPIRED_TASKS + ${je:-0}))
						NOTIFY_ACTIVE=$((NOTIFY_ACTIVE + ${jn:-0}))
						[ "${jr:-0}" -eq 1 ] && NEED_CRON_RELOAD=1
						while IFS= read -r jline; do
							[ -n "$jline" ] && SUMMARY_MSG="${SUMMARY_MSG}${NL}${jline}"
						done
					} < "$rf"
					rm -f "$rf"
				fi
				i=$((i + 1))
			done
		fi
		if [ "$TOTAL_TASKS" -eq 0 ]; then log "没有已启用的任务"
		else
			log "全部任务完成: 共 $TOTAL_TASKS 个，成功 $SUCCESS_TASKS，失败 $FAILED_TASKS"
			if [ "$FAILED_TASKS" -gt 0 ] || { [ "$nof" -ne 1 ] && [ "$NOTIFY_ACTIVE" -gt 0 ]; }; then
				local nt="OpenWrt 签到汇总"; [ "$EXPIRED_TASKS" -gt 0 ] && nt="OpenWrt 签到提醒 (有 Cookie 失效)"
				send_notify "$nt" "共 $TOTAL_TASKS 个任务，成功 $SUCCESS_TASKS，失败 $FAILED_TASKS${SUMMARY_MSG}"
			fi
		fi
	fi
	[ "$NEED_CRON_RELOAD" -eq 1 ] && /etc/init.d/autosign reload >/dev/null 2>&1
	return 0
}

do_runbg() {
	if [ -f "$RUN_PID_FILE" ]; then
		local pid
		pid=$(cat "$RUN_PID_FILE" 2>/dev/null)
		case "$pid" in [0-9]*)
			if kill -0 "$pid" 2>/dev/null; then
				echo "ALREADY_RUNNING:$pid"
				return 0
			fi
		;; esac
		rm -f "$RUN_PID_FILE" 2>/dev/null
	fi
	"$0" run "$1" "$2" >/dev/null 2>&1 </dev/null &
	local bgpid=$!
	printf '%s\n' "$bgpid" > "$RUN_PID_FILE" 2>/dev/null
	echo "STARTED:$bgpid"
}

collect_summary_task() {
	local s="$1" en name _k _v _t _sk _du _sn st="" tm="" sk=0
	config_get_bool en "$s" enabled 0; [ "$en" -ne 1 ] && return 0
	config_get name "$s" name "$s"; SUM_TOTAL=$((SUM_TOTAL + 1))
	if [ -f "$STATUS_FILE" ]; then
		while IFS='|' read -r _k _v _t _sk _du _sn || [ -n "$_k" ]; do
			if [ "$_k" = "$s" ]; then st="$_v"; tm="$_t"; sk="${_sk:-0}"; fi
		done < "$STATUS_FILE"
	fi
	if [ -z "$st" ]; then SUM_PENDING=$((SUM_PENDING + 1)); SUM_LINES="${SUM_LINES}${NL}- ${name}: 尚未运行"; return 0; fi
	if [ "$st" = "ok" ]; then SUM_OK=$((SUM_OK + 1)); SUM_LINES="${SUM_LINES}${NL}- ${name}: 成功 (${tm})"
	elif [ "$st" = "expired" ]; then SUM_FAIL=$((SUM_FAIL + 1)); SUM_LINES="${SUM_LINES}${NL}- ${name}: Cookie 失效 (${tm}, 连续失败 ${sk} 次)"
	else SUM_FAIL=$((SUM_FAIL + 1)); SUM_LINES="${SUM_LINES}${NL}- ${name}: 失败 (${tm}, 连续失败 ${sk} 次)"; fi
}

do_summary() {
	rotate_log; config_load "$CONFIG_NAME"; load_notify_cfg
	[ -z "$N_TYPE" ] || [ "$N_TYPE" = "none" ] && { log "每日汇总跳过: 未启用推送"; return 0; }
	SUM_TOTAL=0; SUM_OK=0; SUM_FAIL=0; SUM_PENDING=0; SUM_LINES=""
	config_foreach collect_summary_task task
	[ "$SUM_TOTAL" -eq 0 ] && { log "每日汇总跳过: 没有已启用的任务"; return 0; }
	local title="OpenWrt 签到日报 ($(date '+%m-%d')): 成功 ${SUM_OK}/${SUM_TOTAL}"
	[ "$SUM_FAIL" -gt 0 ] && title="${title}，异常 ${SUM_FAIL}"
	if send_notify "$title" "已启用任务 ${SUM_TOTAL} 个：成功 ${SUM_OK}，异常 ${SUM_FAIL}，未运行 ${SUM_PENDING}${SUM_LINES}"; then
		log "每日汇总推送成功 (成功 ${SUM_OK}/${SUM_TOTAL}, 异常 ${SUM_FAIL})"; return 0
	else log "每日汇总推送失败"; return 1; fi
}

do_testnotify() {
	rotate_log; config_load "$CONFIG_NAME"; load_notify_cfg
	[ -z "$N_TYPE" ] || [ "$N_TYPE" = "none" ] && { log "未启用消息推送渠道"; exit 1; }
	if send_notify "OpenWrt 定时签到测试" "消息推送配置正常，发送时间: $(date '+%Y-%m-%d %H:%M:%S')"; then
		log "测试推送发送成功 ($N_TYPE)"; exit 0
	else log "测试推送发送失败 ($N_TYPE)"; exit 1; fi
}

case "$1" in
	run) do_run "$2" "$3" ;;
	runbg) do_runbg "$2" "$3" ;;
	summary) do_summary ;;
	testnotify) do_testnotify ;;
	readlog) [ -f "$LOG_FILE" ] && sanitize_text 0 < "$LOG_FILE" ;;
	clearlog) : > "$LOG_FILE"; log "日志已清空" ;;
	*) echo "Usage: $0 {run|runbg [task_id|all] [force]|summary|testnotify|readlog|clearlog}"; exit 1 ;;
esac
