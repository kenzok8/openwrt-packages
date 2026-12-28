#!/bin/sh

LOG_FILE="/var/log/autosign.log"
STATUS_FILE="/tmp/autosign_status.txt"
STATUS_LOCK="/tmp/autosign_status.lock"
MAX_LOG_LINES=200
CONFIG_NAME="autosign"

trap 'rm -f /tmp/autosign_req.$$* /tmp/autosign_notify.$$* /tmp/autosign_inline_*.$$.sh /tmp/autosign_status.txt.tmp.$$ 2>/dev/null' EXIT INT TERM

. /lib/functions.sh

log() {
	local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $1"
	mkdir -p "${LOG_FILE%/*}" 2>/dev/null
	echo "$msg"
	echo "$msg" >> "$LOG_FILE"
}

sanitize_text() {
	local maxb="${1:-0}"
	if [ "$maxb" -gt 0 ]; then
		head -c 1024 | tr -d '\000' | tr '\r\n\t' '   '
	else
		tr -d '\000'
	fi | LC_ALL=C awk -v m="$maxb" '
	BEGIN { for(i=1;i<=255;i++) o[sprintf("%c",i)]=i; out=""; ol=0; vb=0; ib=0 }
	{
		s=$0; n=length(s); i=1; if(!m) out=""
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

rotate_log() {
	[ -f "$LOG_FILE" ] || return 0
	local lc=$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)
	[ "$lc" -gt "$MAX_LOG_LINES" ] && tail -n 80 "$LOG_FILE" > "${LOG_FILE}.tmp.$$" 2>/dev/null && mv "${LOG_FILE}.tmp.$$" "$LOG_FILE"
	rm -f "${LOG_FILE}.tmp.$$" 2>/dev/null
}

json_escape() {
	printf '%s' "$1" | tr '\r' ' ' | sed 's/\\/\\\\/g; s/"/\\"/g' | awk '{printf "%s%s", (NR>1 ? "\\n" : ""), $0}'
}

curl_cfg_escape() {
	printf '%s' "$1" | tr -d '\r\n' | sed 's/\\/\\\\/g; s/"/\\"/g'
}

render_webhook_template() {
	printf '%s' "$1" | T="$2" C="$3" awk '
	function r(s,p,v, o,i,l){ o=""; l=length(p); while((i=index(s,p))>0){ o=o substr(s,1,i-1) v; s=substr(s,i+l) } return o s }
	BEGIN { t=ENVIRON["T"]; c=ENVIRON["C"] }
	{ printf "%s%s", (NR>1?"\n":""), r(r($0,"{{title}}",t),"{{content}}",c) }'
}

get_rand_num() {
	local seed=""
	[ -r /dev/urandom ] && command -v od >/dev/null 2>&1 && seed=$(od -An -N3 -tu4 /dev/urandom 2>/dev/null | tr -d ' \t\r\n')
	[ -z "$seed" ] && seed=$(awk -v s="$(($(date +%s 2>/dev/null || echo 1) + $$))" 'BEGIN{srand(s); print int(rand()*900000)+100000}')
	echo "$seed"
}

get_random_delay() {
	[ -z "$1" ] || [ "$1" -le 0 ] && { echo 0; return; }
	echo $(( $(get_rand_num) % $1 ))
}

expand_vars() {
	case "$1" in
		*"{{timestamp}}"*|*"{{timestamp_ms}}"*|*"{{date}}"*|*"{{ymd}}"*|*"{{rand}}"*|*"{{token}}"*) ;;
		*) printf '%s' "$1"; return 0 ;;
	esac
	local ts=$(date +%s)
	printf '%s' "$1" | V_TS="$ts" V_MS="${ts}000" V_DT="$(date +%Y-%m-%d)" V_YMD="$(date +%Y%m%d)" V_RN="$(( $(get_rand_num) % 900000 + 100000 ))" V_TK="$2" awk '
	function r(s,p,v, o,i,l){ o=""; l=length(p); while((i=index(s,p))>0){ o=o substr(s,1,i-1) v; s=substr(s,i+l) } return o s }
	BEGIN { ts=ENVIRON["V_TS"]; ms=ENVIRON["V_MS"]; dt=ENVIRON["V_DT"]; ymd=ENVIRON["V_YMD"]; rn=ENVIRON["V_RN"]; tk=ENVIRON["V_TK"] }
	{ s=r(r(r(r(r(r($0,"{{timestamp}}",ts),"{{timestamp_ms}}",ms),"{{date}}",dt),"{{ymd}}",ymd),"{{rand}}",rn),"{{token}}",tk); printf "%s%s", (NR>1?"\n":""), s }'
}

update_task_status() {
	local section="$1" status="$2" now=$(date "+%m-%d %H:%M") tmp="${STATUS_FILE}.tmp.$$" try=0 prev=0
	while ! mkdir "$STATUS_LOCK" 2>/dev/null; do
		try=$((try + 1))
		if [ "$try" -ge 5 ]; then rm -rf "$STATUS_LOCK" 2>/dev/null; mkdir "$STATUS_LOCK" 2>/dev/null; break; fi
		sleep 1
	done
	if [ -f "$STATUS_FILE" ]; then
		prev=$(grep "^${section}|" "$STATUS_FILE" 2>/dev/null | tail -n 1 | awk -F'|' '{print ($4+0)}')
		grep -v "^${section}|" "$STATUS_FILE" > "$tmp" 2>/dev/null || true
	else
		: > "$tmp"
	fi
	LAST_FAIL_STREAK=0
	[ "$status" != "ok" ] && LAST_FAIL_STREAK=$(( ${prev:-0} + 1 ))
	printf '%s|%s|%s|%s\n' "$section" "$status" "$now" "$LAST_FAIL_STREAK" >> "$tmp"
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
	IFS='|'
	for kw in $pattern; do
		kw=$(printf '%s' "$kw" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
		[ -n "$kw" ] && grep -qF -- "$kw" "$file" 2>/dev/null && { IFS="$old_ifs"; return 0; }
	done
	IFS="$old_ifs"
	return 1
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
	if command -v curl >/dev/null 2>&1; then
		{
			printf 'silent\nshow-error\ninsecure\nmax-time = 15\nrequest = "POST"\n'
			[ -n "$ctype" ] && printf 'header = "Content-Type: %s"\n' "$(curl_cfg_escape "$ctype")"
			[ -n "$hdr" ] && printf 'header = "%s"\n' "$(curl_cfg_escape "$hdr")"
			[ -n "$proxy" ] && printf 'proxy = "%s"\n' "$(curl_cfg_escape "$proxy")"
			printf 'url = "%s"\n' "$(curl_cfg_escape "$url")"
		} > "${base}.cfg"
		printf '%s' "$payload" > "${base}.body"
		hc=$(curl -K "${base}.cfg" --data-binary "@${base}.body" -o "${base}.resp" -w '%{http_code}' 2>"${base}.err")
		ec=$?
	else
		wget -q -O "${base}.resp" --no-check-certificate --timeout=15 ${ctype:+--header "Content-Type: $ctype"} ${hdr:+--header "$hdr"} --post-data "$payload" "$url" 2>"${base}.err"
		ec=$?; [ "$ec" -eq 0 ] && hc=200 || hc=000
	fi
	if [ "$ec" -ne 0 ] && [ -s "${base}.err" ]; then snip=$(sanitize_text 180 < "${base}.err")
	elif [ -s "${base}.resp" ]; then snip=$(sanitize_text 180 < "${base}.resp"); fi
	rm -f "${base}"*
	[ "$ec" -eq 0 ] && [ -n "$hc" ] && [ "$hc" -ge 200 ] && [ "$hc" -lt 400 ] && return 0
	log "通知推送失败 (exit=$ec, HTTP=$hc${snip:+, $snip})"
	return 1
}

send_notify() {
	local title="$1" content="$2"
	[ -z "$N_TYPE" ] || [ "$N_TYPE" = "none" ] && return 0
	log "发送通知 ($N_TYPE)"

	local full="${title}

${content}"
	local jt=$(json_escape "$title") jc=$(json_escape "$content") jtk=$(json_escape "$N_TOKEN") jf=$(json_escape "$full")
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
			notify_http_post "${cu:-https://api.telegram.org}/bot${N_TOKEN}/sendMessage" "application/json" "{\"chat_id\":\"$(json_escape "$N_SECRET")\",\"text\":\"$jf\"}" "" "$tgp" ;;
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
					local ts="$(date +%s)000"
					local s_enc=$(printf '%s\n%s' "$ts" "$N_SECRET" | openssl dgst -sha256 -hmac "$N_SECRET" -binary 2>/dev/null | openssl base64 -A 2>/dev/null | sed 's/+/%2B/g; s/\//%2F/g; s/=/%3D/g')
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
	local tok=""
	case "$2" in *"("*")"*) tok=$(sed -nE "s/.*${2}.*/\1/p" "$1" 2>/dev/null | head -n 1 | tr -d '\r\n') ;; esac
	[ -z "$tok" ] && tok=$(grep -oE -- "$2" "$1" 2>/dev/null | head -n 1 | tr -d '\r\n')
	[ -n "$tok" ] && printf '%s' "$tok"
}

merge_set_cookies() {
	[ ! -s "$2" ] && return 1
	local np=$(awk 'BEGIN{IGNORECASE=1} /^set-cookie:[ \t]*/{l=$0; sub(/^set-cookie:[ \t]*/,"",l); sub(/\r$/,"",l); sub(/;.*$/,"",l); if(index(l,"=")>1) print l}' "$2" 2>/dev/null)
	[ -z "$np" ] && return 1
	OLD_C="$1" NEW_P="$np" awk '
	BEGIN {
		n=split(ENVIRON["OLD_C"],a,/;[ \t]*/); ol=0
		for(i=1;i<=n;i++){ p=a[i]; gsub(/^[ \t]+|[ \t]+$/,"",p); q=index(p,"="); if(q>1){ k=substr(p,1,q-1); v=substr(p,q+1); if(!(k in s)){o[++ol]=k;s[k]=1} kv[k]=v } }
		m=split(ENVIRON["NEW_P"],b,/\n/); ch=0
		for(i=1;i<=m;i++){ p=b[i]; q=index(p,"="); if(q>1){ k=substr(p,1,q-1); v=substr(p,q+1); if(v==""||v=="deleted") continue; if(!(k in s)){o[++ol]=k;s[k]=1;ch=1} else if(kv[k]!=v) ch=1; kv[k]=v } }
		if(!ch) exit 2
		for(i=1;i<=ol;i++) printf "%s%s=%s", (i>1?"; ":""), o[i], kv[o[i]]
	}'
}

execute_http_task() {
	local task_id="$1" name="$2" raw_url="$3" method="${4:-GET}" raw_headers="$5" raw_cookie="$6" raw_data="$7"
	local match_kw="$8" fail_kw="$9" match_re="${10}" proxy="${11}" retries="${12:-1}" interval="${13:-10}"
	local pre_url="${14}" pre_method="${15:-GET}" pre_data="${16}" pre_regex="${17}" auto_ck="${18:-0}"

	LAST_SNIPPET=""
	[ -z "$raw_url" ] && { log "[$name] 未填写请求 URL，跳过"; return 1; }

	local has_curl=0 attempt=1 status_code=1
	command -v curl >/dev/null 2>&1 && has_curl=1

	while [ "$attempt" -le "$retries" ]; do
		log "[$name] 发送请求 ($attempt/$retries)${proxy:+ [代理]}"
		local base="/tmp/autosign_req.$$" tok="" use_jar=0 ec=0 hc=""

		if [ -n "$pre_url" ] && [ "$has_curl" -eq 1 ]; then
			local epu=$(expand_vars "$pre_url" "") epc=$(expand_vars "$raw_cookie" "") epd=$(expand_vars "$pre_data" "")
			{
				printf 'silent\nshow-error\ninsecure\nlocation\nmax-time = 20\nrequest = "%s"\ncookie-jar = "%s"\n' \
					"$(curl_cfg_escape "$pre_method")" "$(curl_cfg_escape "${base}.jar")"
				[ -n "$proxy" ] && printf 'proxy = "%s"\n' "$(curl_cfg_escape "$proxy")"
				[ -n "$epc" ] && printf 'header = "Cookie: %s"\n' "$(curl_cfg_escape "$epc")"
				if [ "$pre_method" = "POST" ] && [ -n "$epd" ]; then
					case "$epd" in \{*|\[*) printf 'header = "Content-Type: application/json"\n' ;; esac
				fi
				printf 'url = "%s"\n' "$(curl_cfg_escape "$epu")"
			} > "${base}.pre.cfg"
			local pc
			if [ "$pre_method" = "POST" ] && [ -n "$epd" ]; then
				printf '%s' "$epd" > "${base}.pre.body"
				pc=$(curl -K "${base}.pre.cfg" --data-binary "@${base}.pre.body" -o "${base}.pre.resp" -w '%{http_code}' 2>"${base}.err")
			else
				pc=$(curl -K "${base}.pre.cfg" -o "${base}.pre.resp" -w '%{http_code}' 2>"${base}.err")
			fi
			if [ $? -eq 0 ] && [ -s "${base}.pre.resp" ]; then
				[ -s "${base}.jar" ] && use_jar=1
				command -v gzip >/dev/null 2>&1 && gzip -t "${base}.pre.resp" 2>/dev/null && gzip -dc "${base}.pre.resp" > "${base}.pre.dec" 2>/dev/null && mv "${base}.pre.dec" "${base}.pre.resp"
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

		local url=$(expand_vars "$raw_url" "$tok") headers=$(expand_vars "$raw_headers" "$tok")
		local cookie=$(expand_vars "$raw_cookie" "$tok") data=$(expand_vars "$raw_data" "$tok")

		if [ "$has_curl" -eq 1 ]; then
			{
				printf 'silent\nshow-error\ninsecure\nlocation\nmax-time = 30\nrequest = "%s"\n' "$(curl_cfg_escape "$method")"
				[ "$auto_ck" = "1" ] && printf 'dump-header = "%s"\n' "$(curl_cfg_escape "${base}.hdr")"
				[ -n "$proxy" ] && printf 'proxy = "%s"\n' "$(curl_cfg_escape "$proxy")"
				[ "$use_jar" -eq 1 ] && printf 'cookie = "%s"\n' "$(curl_cfg_escape "${base}.jar")"
				[ -n "$cookie" ] && printf 'header = "Cookie: %s"\n' "$(curl_cfg_escape "$cookie")"
				if [ -n "$headers" ]; then
					local oifs="$IFS" h
					IFS='
'
					for h in $headers; do
						h=$(printf '%s' "$h" | tr -d '\r')
						[ -z "$h" ] && continue
						case "$(printf '%s' "$h" | tr 'A-Z' 'a-z')" in accept-encoding:*) continue ;; esac
						printf 'header = "%s"\n' "$(curl_cfg_escape "$h")"
					done
					IFS="$oifs"
				fi
				printf 'url = "%s"\n' "$(curl_cfg_escape "$url")"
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
			case "$method" in POST|PUT|PATCH|DELETE) [ -n "$data" ] && set -- "$@" --post-data "$data" ;; esac
			wget "$@" "$url" 2>"${base}.err"
			ec=$?; [ "$ec" -eq 0 ] && hc=200 || hc=000
		fi

		[ "$ec" -eq 0 ] && [ -s "${base}.resp" ] && command -v gzip >/dev/null 2>&1 && gzip -t "${base}.resp" 2>/dev/null && gzip -dc "${base}.resp" > "${base}.dec" 2>/dev/null && mv "${base}.dec" "${base}.resp"

		local mf="${base}.resp" snip=""
		if [ "$ec" -ne 0 ] && [ -s "${base}.err" ]; then
			snip=$(sanitize_text 200 < "${base}.err")
		elif [ -s "${base}.resp" ]; then
			if command -v iconv >/dev/null 2>&1 && head -c 512 "${base}.resp" 2>/dev/null | grep -qiE '(encoding|charset)=["'\'']?gb(k|2312|18030)'; then
				iconv -f GB18030 -t UTF-8//IGNORE "${base}.resp" > "${base}.utf8" 2>/dev/null && [ -s "${base}.utf8" ] && { mf="${base}.utf8"; snip=$(sanitize_text 200 < "${base}.utf8"); }
			fi
			[ -z "$snip" ] && snip=$(sanitize_text 200 < "${base}.resp")
		fi
		LAST_SNIPPET="$snip"

		if [ "$ec" -eq 0 ] && [ -n "$hc" ]; then
			if [ -n "$fail_kw" ] && match_keywords "$mf" "$fail_kw" "$match_re"; then
				log "[$name] 命中失效关键词，疑似 Cookie 已过期 (HTTP $hc)"
				[ -n "$snip" ] && log "[$name] 响应: $snip"
				rm -f "${base}"*; status_code=2; break
			fi
			local matched=1
			[ -n "$match_kw" ] && { match_keywords "$mf" "$match_kw" "$match_re" || matched=0; }
			if [ "$hc" -ge 200 ] && [ "$hc" -lt 400 ] && [ "$matched" -eq 1 ]; then
				log "[$name] 成功 (HTTP $hc)"
				[ -n "$snip" ] && log "[$name] 响应: $snip"
				if [ "$auto_ck" = "1" ] && [ -s "${base}.hdr" ]; then
					local mck
					mck=$(merge_set_cookies "$raw_cookie" "${base}.hdr")
					if [ $? -eq 0 ] && [ -n "$mck" ]; then
						uci set "${CONFIG_NAME}.${task_id}.cookie=${mck}" 2>/dev/null && uci commit "$CONFIG_NAME" 2>/dev/null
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
	local os=$(printf '%s' "$out" | sanitize_text 500)
	LAST_SNIPPET=$(printf '%s' "$out" | sanitize_text 160)
	if [ "$ec" -eq 0 ]; then
		log "[$name] 脚本执行成功"; [ -n "$os" ] && log "[$name] 输出: $os"; return 0
	else
		log "[$name] 脚本执行失败 (exit=$ec)"; [ -n "$os" ] && log "[$name] 输出: $os"; return 1
	fi
}

run_task() {
	local s="$1" force="$2" en name type url method pm pu pre_u pre_m pre_d pre_r ack hdr ck data mkw fkw mre scmd scont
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
	config_get scmd "$s" script_cmd ""; config_get scont "$s" script_content ""

	TOTAL_TASKS=$((TOTAL_TASKS + 1)); LAST_SNIPPET=""; LAST_FAIL_STREAK=0
	local res=0
	if [ "$type" = "http" ]; then
		execute_http_task "$s" "$name" "$url" "$method" "$hdr" "$ck" "$data" "$mkw" "$fkw" "$mre" \
			"$(resolve_proxy "$pm" "$pu" "$GLOBAL_PROXY")" "$RETRY_COUNT" "$RETRY_INTERVAL" "$pre_u" "$pre_m" "$pre_d" "$pre_r" "$ack"
		res=$?
	elif [ "$type" = "script" ]; then
		execute_script_task "$s" "$name" "script" "$scmd"; res=$?
	elif [ "$type" = "inline" ]; then
		execute_script_task "$s" "$name" "inline" "$scont"; res=$?
	fi

	local rnote=""
	[ "$NOTIFY_INCLUDE_RESP" = "1" ] && [ -n "$LAST_SNIPPET" ] && rnote=" | $(printf '%s' "$LAST_SNIPPET" | sanitize_text 120)"

	if [ "$res" -eq 0 ]; then
		SUCCESS_TASKS=$((SUCCESS_TASKS + 1)); update_task_status "$s" "ok"
		SUMMARY_MSG="${SUMMARY_MSG}
- ${name}: 成功${rnote}"
	else
		FAILED_TASKS=$((FAILED_TASKS + 1))
		local fl="失败"
		if [ "$res" -eq 2 ]; then EXPIRED_TASKS=$((EXPIRED_TASKS + 1)); update_task_status "$s" "expired"; fl="失败 (疑似 Cookie 已失效)"
		else update_task_status "$s" "fail"; fi
		local fn=""
		if [ "$IS_FORCE_MODE" != "1" ] && [ "$MAX_FAIL_DISABLE" -gt 0 ] && [ "$LAST_FAIL_STREAK" -ge "$MAX_FAIL_DISABLE" ]; then
			uci set "${CONFIG_NAME}.${s}.enabled=0" 2>/dev/null && uci commit "$CONFIG_NAME" 2>/dev/null
			NEED_CRON_RELOAD=1; fn=" [连续失败 ${LAST_FAIL_STREAK} 次，已自动暂停]"
			log "[$name] 连续失败 ${LAST_FAIL_STREAK} 次，已触发熔断自动暂停"
		fi
		SUMMARY_MSG="${SUMMARY_MSG}
- ${name}: ${fl}${fn}${rnote}"
	fi
}

do_run() {
	local target="${1:-all}" force="$2"
	[ "$target" = "force" ] && { target="all"; force="force"; }
	rotate_log; config_load "$CONFIG_NAME"; load_notify_cfg

	local gen rdelay nof
	config_get_bool gen global enabled 0; config_get rdelay global random_delay 0
	config_get RETRY_COUNT global retry_count 3; config_get RETRY_INTERVAL global retry_interval 60
	config_get MAX_FAIL_DISABLE global max_fail_disable 0
	config_get_bool nof global notify_on_fail 0; config_get_bool NOTIFY_INCLUDE_RESP global notify_include_resp 1

	[ "$force" != "force" ] && [ "$gen" -ne 1 ] && { log "总开关未启用，跳过本次执行"; exit 0; }
	IS_FORCE_MODE=0; [ "$force" = "force" ] && { IS_FORCE_MODE=1; RETRY_COUNT=1; }
	TOTAL_TASKS=0; SUCCESS_TASKS=0; FAILED_TASKS=0; EXPIRED_TASKS=0; NEED_CRON_RELOAD=0; SUMMARY_MSG=""

	if [ "$target" != "all" ]; then
		local tname ttype
		config_get tname "$target" name ""; config_get ttype "$target" type ""
		[ -z "$tname" ] && [ -z "$ttype" ] && { log "任务 [$target] 不存在，请先保存并应用配置"; exit 1; }
		tname="${tname:-$target}"
		log "开始执行任务 [$tname]"
		[ "$IS_FORCE_MODE" != "1" ] && [ "$rdelay" -gt 0 ] && { local d=$(get_random_delay "$rdelay"); log "[$tname] 随机延迟 $d 秒"; sleep "$d"; }
		run_task "$target" "$IS_FORCE_MODE"
		if [ "$TOTAL_TASKS" -eq 0 ]; then log "[$tname] 任务未启用"
		else
			local ss="失败"; [ "$SUCCESS_TASKS" -gt 0 ] && ss="成功"; [ "$EXPIRED_TASKS" -gt 0 ] && ss="Cookie 失效"
			log "任务 [$tname] 结束: $ss"
			if [ "$nof" -ne 1 ] || [ "$FAILED_TASKS" -gt 0 ]; then
				send_notify "OpenWrt 签到: $tname ($ss)" "任务 $tname 执行结束: $ss${SUMMARY_MSG}"
			fi
		fi
	else
		log "开始执行全部任务"
		[ "$IS_FORCE_MODE" != "1" ] && [ "$rdelay" -gt 0 ] && { local d=$(get_random_delay "$rdelay"); log "随机延迟 $d 秒"; sleep "$d"; }
		config_foreach run_task task
		if [ "$TOTAL_TASKS" -eq 0 ]; then log "没有已启用的任务"
		else
			log "全部任务完成: 共 $TOTAL_TASKS 个，成功 $SUCCESS_TASKS，失败 $FAILED_TASKS"
			if [ "$nof" -ne 1 ] || [ "$FAILED_TASKS" -gt 0 ]; then
				local nt="OpenWrt 签到汇总"; [ "$EXPIRED_TASKS" -gt 0 ] && nt="OpenWrt 签到提醒 (有 Cookie 失效)"
				send_notify "$nt" "共 $TOTAL_TASKS 个任务，成功 $SUCCESS_TASKS，失败 $FAILED_TASKS${SUMMARY_MSG}"
			fi
		fi
	fi
	[ "$NEED_CRON_RELOAD" -eq 1 ] && /etc/init.d/autosign reload >/dev/null 2>&1
	return 0
}

collect_summary_task() {
	local s="$1" en name line=""
	config_get_bool en "$s" enabled 0; [ "$en" -ne 1 ] && return 0
	config_get name "$s" name "$s"; SUM_TOTAL=$((SUM_TOTAL + 1))
	[ -f "$STATUS_FILE" ] && line=$(grep "^${s}|" "$STATUS_FILE" 2>/dev/null | tail -n 1)
	if [ -z "$line" ]; then SUM_PENDING=$((SUM_PENDING + 1)); SUM_LINES="${SUM_LINES}
- ${name}: 尚未运行"; return 0; fi
	local st=$(printf '%s' "$line" | awk -F'|' '{print $2}') tm=$(printf '%s' "$line" | awk -F'|' '{print $3}') sk=$(printf '%s' "$line" | awk -F'|' '{print ($4+0)}')
	if [ "$st" = "ok" ]; then SUM_OK=$((SUM_OK + 1)); SUM_LINES="${SUM_LINES}
- ${name}: 成功 (${tm})"
	elif [ "$st" = "expired" ]; then SUM_FAIL=$((SUM_FAIL + 1)); SUM_LINES="${SUM_LINES}
- ${name}: Cookie 失效 (${tm}, 连续失败 ${sk} 次)"
	else SUM_FAIL=$((SUM_FAIL + 1)); SUM_LINES="${SUM_LINES}
- ${name}: 失败 (${tm}, 连续失败 ${sk} 次)"; fi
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
	summary) do_summary ;;
	testnotify) do_testnotify ;;
	readlog) [ -f "$LOG_FILE" ] && sanitize_text 0 < "$LOG_FILE" ;;
	clearlog) mkdir -p "${LOG_FILE%/*}" 2>/dev/null; : > "$LOG_FILE"; log "日志已清空" ;;
	*) echo "Usage: $0 {run [task_id|all] [force]|summary|testnotify|readlog|clearlog}"; exit 1 ;;
esac
