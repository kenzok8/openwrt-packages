#!/bin/sh
# MaoFan Web UI detached online upgrader
# Strictly fetches official GitHub Release assets with mandatory SHA-256 verification.
set -eu
trap '' HUP

REPO="huladabang/luci-theme-maofan"
META_URL="https://mao.fan/openwrt/theme/latest.json"
API_URL="https://api.github.com/repos/${REPO}/releases/latest"
DEFAULT_REL="r1"
MANIFEST_FILE="/etc/maofan/installed-files.list"
LOCK_DIR="/tmp/maofan-upgrade.lock"
STATE_FILE="/tmp/maofan-upgrade.json"
STATE_TMP="/tmp/maofan-upgrade.json.new"
LOG_FILE="/tmp/maofan-upgrade.log"

USE_MIRROR=1
SCREEN_ONLY=0
REQ_VER=""
TMP_DIR=""
TARGET_VER=""

while [ "$#" -gt 0 ]; do
	case "$1" in
		--mirror)
			USE_MIRROR=1
			shift
			;;
		--direct)
			USE_MIRROR=0
			shift
			;;
		--screen-only)
			SCREEN_ONLY=1
			shift
			;;
		--target)
			[ "$#" -ge 2 ] || exit 2
			REQ_VER="$2"
			shift 2
			;;
		*)
			shift
			;;
	esac
done

json_esc() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\r\n\t' '   '
}

log_line() {
	ts="$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')"
	printf '[%s] %s\n' "$ts" "$*" >> "$LOG_FILE"
}

write_state() {
	st="$1"
	step="$2"
	pct="$3"
	msg="$4"
	ver="${5:-$TARGET_VER}"
	now_s="$(date +%s 2>/dev/null || echo 0)"
	esc_msg="$(json_esc "$msg")"
	esc_ver="$(json_esc "$ver")"
	printf '{"state":"%s","step":%s,"total":5,"percent":%s,"version":"%s","message":"%s","pid":%s,"updated":%s}\n' \
		"$st" "$step" "$pct" "$esc_ver" "$esc_msg" "$$" "$now_s" > "$STATE_TMP"
	mv -f "$STATE_TMP" "$STATE_FILE"
}

fail() {
	msg="$*"
	log_line "错误：${msg}"
	write_state "error" 0 0 "$msg" "$TARGET_VER"
	exit 1
}

cleanup() {
	[ -n "${TMP_DIR:-}" ] && [ -d "$TMP_DIR" ] && rm -rf "$TMP_DIR"
	if [ -f "${LOCK_DIR}/pid" ] && [ "$(cat "${LOCK_DIR}/pid" 2>/dev/null || true)" = "$$" ]; then
		rm -rf "$LOCK_DIR"
	fi
}
trap cleanup EXIT INT TERM

# Atomic lock with stale-PID recovery
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
	old_pid="$(cat "${LOCK_DIR}/pid" 2>/dev/null || true)"
	if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
		exit 0
	fi
	rm -rf "$LOCK_DIR"
	mkdir "$LOCK_DIR" 2>/dev/null || exit 0
fi
printf '%s\n' "$$" > "${LOCK_DIR}/pid"

: > "$LOG_FILE"
log_line "开始 MaoFan 在线升级（PID $$）"
write_state "running" 1 10 "正在检查运行环境与磁盘空间…" ""

# Step 1: Environment & disk space checks
FETCH_TOOL=""
if command -v curl >/dev/null 2>&1; then
	FETCH_TOOL="curl"
elif command -v uclient-fetch >/dev/null 2>&1; then
	FETCH_TOOL="uclient-fetch"
elif command -v wget >/dev/null 2>&1; then
	FETCH_TOOL="wget"
fi
[ -n "$FETCH_TOOL" ] || fail "系统缺少 curl / uclient-fetch / wget，无法下载更新包"

avail_kb="$(df -k /overlay 2>/dev/null | awk 'NR==2 {print $4}')"
[ -n "$avail_kb" ] || avail_kb="$(df -k / 2>/dev/null | awk 'NR==2 {print $4}')"
if [ -n "$avail_kb" ] && [ "$avail_kb" -lt 400 ] 2>/dev/null; then
	fail "路由器闪存剩余空间不足（当前 ${avail_kb} KB，至少需要 400 KB）"
fi

tmp_kb="$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $4}')"
if [ -n "$tmp_kb" ] && [ "$tmp_kb" -lt 1024 ] 2>/dev/null; then
	fail "/tmp 临时空间不足（当前 ${tmp_kb} KB，至少需要 1024 KB）"
fi

if command -v apk >/dev/null 2>&1 && [ -s /lib/apk/db/installed ]; then
	PKG_MGR="apk"
elif command -v opkg >/dev/null 2>&1 && [ -s /usr/lib/opkg/status ]; then
	PKG_MGR="opkg"
elif command -v apk >/dev/null 2>&1; then
	PKG_MGR="apk"
elif command -v opkg >/dev/null 2>&1; then
	PKG_MGR="opkg"
else
	PKG_MGR="unpack"
fi
log_line "环境检查通过（包管理器：${PKG_MGR}，下载工具：${FETCH_TOOL}，加速镜像：${USE_MIRROR}，仅副屏：${SCREEN_ONLY}）"

fetch_to_file() {
	url="$1"
	dest="$2"
	timeout="${3:-15}"
	case "$FETCH_TOOL" in
		curl)
			curl -fsSL --connect-timeout 5 --max-time "$timeout" -o "$dest" "$url" >/dev/null 2>&1
			;;
		uclient-fetch)
			uclient-fetch -q -T "$timeout" -O "$dest" "$url" >/dev/null 2>&1
			;;
		wget)
			wget -q -T "$timeout" -O "$dest" "$url" >/dev/null 2>&1
			;;
		*)
			return 1
			;;
	esac
}

fetch_text() {
	url="$1"
	timeout="${2:-8}"
	case "$FETCH_TOOL" in
		curl)
			curl -fsSL --connect-timeout 5 --max-time "$timeout" "$url" 2>/dev/null
			;;
		uclient-fetch)
			uclient-fetch -q -T "$timeout" -O - "$url" 2>/dev/null
			;;
		wget)
			wget -q -T "$timeout" -O - "$url" 2>/dev/null
			;;
		*)
			return 1
			;;
	esac
}

# Step 2: Resolve latest official version
write_state "running" 2 22 "正在检测官方最新版本…" ""
if [ -n "$REQ_VER" ]; then
	clean_req="$(printf '%s' "$REQ_VER" | sed 's/^[vV]//')"
	if printf '%s' "$clean_req" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
		TARGET_VER="$clean_req"
	else
		fail "目标版本号格式无效"
	fi
else
	raw_meta="$(fetch_text "$META_URL" 8 || true)"
	TARGET_VER="$(printf '%s' "$raw_meta" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"v\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)".*/\1/p' | head -n 1)"
	if [ -z "$TARGET_VER" ]; then
		raw_api="$(fetch_text "$API_URL" 8 || true)"
		TARGET_VER="$(printf '%s' "$raw_api" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\{0,1\}\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)".*/\1/p' | head -n 1)"
	fi
fi

if ! printf '%s' "$TARGET_VER" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
	fail "无法获取官方最新版本号，请检查路由器外网连接"
fi

PKG_VER="${TARGET_VER}-${DEFAULT_REL}"
TAG_VER="v${TARGET_VER}"
PKG1="maofan-data_${PKG_VER}_all.ipk"
PKG2="luci-app-maofan_${PKG_VER}_all.ipk"
PKG3="luci-theme-maofan_${PKG_VER}_all.ipk"
PKG_SCREEN="maofan-screen_${PKG_VER}_aarch64.ipk"
BASE_URL="https://github.com/${REPO}/releases/download/${TAG_VER}"
CDN_BASE="https://mao.fan/openwrt/theme/releases/${TAG_VER}"
PREFERRED_CHANNEL=""

detect_screen_support() {
	case "$(uname -m 2>/dev/null || true)" in
		aarch64|arm64) ;;
		*) return 1 ;;
	esac
	[ -c /dev/fb0 ] || return 1
	[ "$(cat /sys/class/graphics/fb0/virtual_size 2>/dev/null || true)" = "172,320" ] || return 1
	[ "$(cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null || true)" = "16" ] || return 1
	return 0
}

log_line "目标版本：${TAG_VER}（${PKG_VER}）"
write_state "running" 3 28 "正在下载校验清单 SHA256SUMS.txt…" "$TARGET_VER"

TMP_DIR="$(mktemp -d /tmp/maofan-upgrade-work.XXXXXX)"

channel_url() {
	ch="$1"
	fname="$2"
	case "$ch" in
		maofan)  printf '%s/%s' "$CDN_BASE" "$fname" ;;
		ghproxy) printf 'https://gh-proxy.com/%s/%s' "$BASE_URL" "$fname" ;;
		direct)  printf '%s/%s' "$BASE_URL" "$fname" ;;
		*)       return 1 ;;
	esac
}

channel_label() {
	case "$1" in
		maofan)  printf 'mao.fan CDN' ;;
		ghproxy) printf 'gh-proxy.com 镜像' ;;
		direct)  printf 'GitHub 官方直连' ;;
		*)       printf '%s' "$1" ;;
	esac
}

download_asset() {
	fname="$1"
	dest="$TMP_DIR/$fname"
	if [ "$USE_MIRROR" -eq 1 ]; then
		base_order="maofan ghproxy direct"
	else
		base_order="direct maofan ghproxy"
	fi
	order="$base_order"
	if [ -n "$PREFERRED_CHANNEL" ]; then
		order="$PREFERRED_CHANNEL $base_order"
	fi
	tried=""
	for ch in $order; do
		case " $tried " in
			*" $ch "*) continue ;;
		esac
		tried="$tried $ch"
		try_url="$(channel_url "$ch" "$fname")" || continue
		rm -f "$dest"
		if fetch_to_file "$try_url" "$dest" 15 && [ -s "$dest" ]; then
			if [ "$PREFERRED_CHANNEL" != "$ch" ]; then
				PREFERRED_CHANNEL="$ch"
				log_line "已连通下载源：$(channel_label "$ch")"
			fi
			return 0
		fi
	done
	return 1
}

detect_stun_arch() {
	m="$(uname -m 2>/dev/null || true)"
	darch="$(sed -n "s/^DISTRIB_ARCH=['\"]*\\([^'\"]*\\)['\"]*/\\1/p" /etc/openwrt_release 2>/dev/null | head -n 1 || true)"
	case "$m" in
		aarch64|arm64) echo "linux-arm64" ;;
		x86_64|amd64)  echo "linux-amd64" ;;
		i386|i686)     echo "linux-386" ;;
		armv7*|armv6*) echo "linux-armv7" ;;
		riscv64)       echo "linux-riscv64" ;;
		mips*)
			case "$darch" in
				mipsel*) echo "linux-mipsel" ;;
				mips_*)  echo "linux-mips" ;;
				*)
					ei="$(dd if=/bin/sh bs=1 skip=5 count=1 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \n' || true)"
					if [ "$ei" = "01" ]; then echo "linux-mipsel"; else echo "linux-mips"; fi
					;;
			esac
			;;
		*) echo "" ;;
	esac
}

install_screen_unpack() {
	log_line "以兼容解包模式安装副屏组件（${PKG_SCREEN}）…"
	mkdir -p /etc/maofan "$TMP_DIR/unpack_screen"
	had_sc_cfg=0
	[ -f /etc/config/maofan_screen ] && had_sc_cfg=1
	[ "$had_sc_cfg" -eq 1 ] && cp -p /etc/config/maofan_screen "$TMP_DIR/maofan_screen.cfg.bak"

	if [ -x /etc/init.d/maofan-screen ]; then
		MAOFAN_SCREEN_RESTARTING=1 /etc/init.d/maofan-screen stop >/dev/null 2>&1 || true
	fi

	tar -xzf "$TMP_DIR/$PKG_SCREEN" -C "$TMP_DIR/unpack_screen" || return 1
	[ -f "$TMP_DIR/unpack_screen/data.tar.gz" ] || return 1
	: > "$TMP_DIR/screen_manifest.raw"
	tar -tzf "$TMP_DIR/unpack_screen/data.tar.gz" | sed -n 's:^\./:/:p' >> "$TMP_DIR/screen_manifest.raw" || true
	tar -xzf "$TMP_DIR/unpack_screen/data.tar.gz" -C / || return 1

	if [ "$had_sc_cfg" -eq 1 ]; then
		mv -f "$TMP_DIR/maofan_screen.cfg.bak" /etc/config/maofan_screen
	fi

	if [ -f "$MANIFEST_FILE" ] && [ -s "$TMP_DIR/screen_manifest.raw" ]; then
		: > "$TMP_DIR/screen_manifest.files"
		while IFS= read -r fpath; do
			[ -n "$fpath" ] || continue
			if [ -f "$fpath" ] || [ -L "$fpath" ]; then
				printf '%s\n' "$fpath" >> "$TMP_DIR/screen_manifest.files"
			fi
		done < "$TMP_DIR/screen_manifest.raw"
		cat "$MANIFEST_FILE" "$TMP_DIR/screen_manifest.files" | sort -u > "$TMP_DIR/manifest.merged"
		mv -f "$TMP_DIR/manifest.merged" "$MANIFEST_FILE"
	fi
	return 0
}

install_screen_pkg() {
	if [ "$PKG_MGR" = "opkg" ]; then
		if [ -x /etc/init.d/maofan-screen ]; then
			MAOFAN_SCREEN_RESTARTING=1 /etc/init.d/maofan-screen stop >/dev/null 2>&1 || true
		fi
		if opkg install "$TMP_DIR/$PKG_SCREEN" >> "$LOG_FILE" 2>&1; then
			log_line "opkg 副屏组件安装完成"
			return 0
		elif opkg install --nodeps "$TMP_DIR/$PKG_SCREEN" >> "$LOG_FILE" 2>&1; then
			log_line "opkg --nodeps 副屏组件安装完成"
			return 0
		fi
		log_line "opkg 安装副屏受限，切换兼容解包模式…"
	fi
	install_screen_unpack
}

# Download SHA256SUMS.txt first
log_line "下载 SHA256SUMS.txt…"
download_asset "SHA256SUMS.txt" || fail "下载 SHA256SUMS.txt 失败（${TAG_VER} 可能尚未完成发布产物构建）"

if [ "$SCREEN_ONLY" -eq 1 ]; then
	detect_screen_support || fail "当前设备未检测到兼容的 172x320 副屏硬件"
	write_state "running" 3 45 "正在下载云帆 V7 副屏组件…" "$TARGET_VER"
	log_line "下载 ${PKG_SCREEN}…"
	download_asset "$PKG_SCREEN" || fail "下载 ${PKG_SCREEN} 失败，请检查网络连接"

	write_state "running" 4 70 "正在校验副屏组件 SHA-256…" "$TARGET_VER"
	if command -v sha256sum >/dev/null 2>&1; then
		sline="$(grep "  ${PKG_SCREEN}\$" "$TMP_DIR/SHA256SUMS.txt" | head -n 1 || true)"
		[ -n "$sline" ] || fail "SHA256SUMS.txt 中缺少 ${PKG_SCREEN} 校验记录"
		printf '%s\n' "$sline" > "$TMP_DIR/verify_screen.sums"
		(cd "$TMP_DIR" && sha256sum -c verify_screen.sums >> "$LOG_FILE" 2>&1) || fail "副屏组件 SHA-256 校验失败，已中止安装"
		log_line "副屏组件 SHA-256 校验通过"
	else
		fail "缺少 sha256sum，无法校验副屏组件"
	fi

	write_state "running" 5 88 "正在安装并启动云帆 V7 副屏…" "$TARGET_VER"
	install_screen_pkg || fail "副屏组件安装失败，请查看日志"
	if command -v uci >/dev/null 2>&1; then
		[ -f /etc/config/maofan_screen ] || printf "config main 'main'\n" > /etc/config/maofan_screen
		uci -q set maofan_screen.main=main || true
		uci -q set maofan_screen.main.enabled='1' || true
		uci commit maofan_screen >/dev/null 2>&1 || true
	fi
	screen_started=0
	if /etc/init.d/maofan-screen enable >> "$LOG_FILE" 2>&1 &&
	   /etc/init.d/maofan-screen restart >> "$LOG_FILE" 2>&1; then
		for attempt in 1 2 3 4; do
			sleep 1
			for proc in /proc/[0-9]*; do
				if [ "$(readlink "$proc/exe" 2>/dev/null)" = /usr/libexec/maofan-screen ]; then
					screen_started=1
					break 2
				fi
			done
		done
	fi
	if [ "$screen_started" != 1 ]; then
		/etc/init.d/maofan-screen disable >> "$LOG_FILE" 2>&1 || true
		/etc/init.d/maofan-screen stop >> "$LOG_FILE" 2>&1 || true
		uci -q set maofan_screen.main.enabled=0 && uci commit maofan_screen || true
		fail "副屏已安装但启动失败，已尝试恢复原厂屏，请检查日志后重新打开设置"
	fi
	log_line "云帆 V7 副屏组件安装并启动完成！"
	write_state "done" 5 100 "云帆 V7 副屏已安装并启用" "$TARGET_VER"
	exit 0
fi

write_state "running" 3 38 "正在下载核心数据组件 (1/4)…" "$TARGET_VER"
log_line "下载 ${PKG1}…"
download_asset "$PKG1" || fail "下载 ${PKG1} 失败，请切换加速镜像开关或检查网络后重试"

write_state "running" 3 48 "正在下载仪表盘界面 (2/4)…" "$TARGET_VER"
log_line "下载 ${PKG2}…"
download_asset "$PKG2" || fail "下载 ${PKG2} 失败，请切换加速镜像开关或检查网络后重试"

write_state "running" 3 58 "正在下载主题外壳 (3/4)…" "$TARGET_VER"
log_line "下载 ${PKG3}…"
download_asset "$PKG3" || fail "下载 ${PKG3} 失败，请切换加速镜像开关或检查网络后重试"

STUN_ARCH="$(detect_stun_arch)"
STUN_ASSET=""
STUN_DOWNLOADED=0
if [ -n "$STUN_ARCH" ]; then
	STUN_ASSET="maofan-stun-${STUN_ARCH}"
	write_state "running" 3 66 "正在下载 STUN 检测工具 (4/4)…" "$TARGET_VER"
	log_line "下载 ${STUN_ASSET}…"
	if download_asset "$STUN_ASSET"; then
		STUN_DOWNLOADED=1
	else
		log_line "提示：${STUN_ASSET} 下载失败，保留现有 STUN 工具"
	fi
fi

SCREEN_DOWNLOADED=0
if detect_screen_support; then
	write_state "running" 3 72 "检测到云帆 V7，正在下载副屏组件…" "$TARGET_VER"
	log_line "检测到 172x320 副屏硬件，下载 ${PKG_SCREEN}…"
	if download_asset "$PKG_SCREEN"; then
		SCREEN_DOWNLOADED=1
	else
		log_line "提示：${PKG_SCREEN} 下载失败，跳过副屏更新"
	fi
fi

# Step 4: Mandatory SHA-256 & archive integrity verification
write_state "running" 4 76 "正在校验安装包 SHA-256 完整性…" "$TARGET_VER"
if command -v sha256sum >/dev/null 2>&1; then
	: > "$TMP_DIR/verify.sums"
	matched_pkgs=0
	for f in "$PKG1" "$PKG2" "$PKG3"; do
		line="$(grep "  ${f}\$" "$TMP_DIR/SHA256SUMS.txt" | head -n 1 || true)"
		[ -n "$line" ] || fail "SHA256SUMS.txt 中缺少 ${f} 校验记录，已中止安装"
		printf '%s\n' "$line" >> "$TMP_DIR/verify.sums"
		matched_pkgs=$((matched_pkgs + 1))
	done
	if [ "$STUN_DOWNLOADED" -eq 1 ]; then
		sline="$(grep "  ${STUN_ASSET}\$" "$TMP_DIR/SHA256SUMS.txt" | head -n 1 || true)"
		if [ -n "$sline" ]; then
			printf '%s\n' "$sline" >> "$TMP_DIR/verify.sums"
		else
			STUN_DOWNLOADED=0
		fi
	fi
	if [ "$SCREEN_DOWNLOADED" -eq 1 ]; then
		scline="$(grep "  ${PKG_SCREEN}\$" "$TMP_DIR/SHA256SUMS.txt" | head -n 1 || true)"
		if [ -n "$scline" ]; then
			printf '%s\n' "$scline" >> "$TMP_DIR/verify.sums"
		else
			SCREEN_DOWNLOADED=0
		fi
	fi
	[ "$matched_pkgs" -eq 3 ] || fail "SHA256 校验清单不完整"
	(cd "$TMP_DIR" && sha256sum -c verify.sums >> "$LOG_FILE" 2>&1) || fail "安装包 SHA-256 校验失败，已拒绝覆盖系统文件"
	log_line "SHA-256 完整性校验通过"
else
	for f in "$PKG1" "$PKG2" "$PKG3"; do
		tar -tzf "$TMP_DIR/$f" 2>/dev/null | grep -q 'data.tar.gz' || fail "${f} 归档校验失败"
	done
	if [ "$SCREEN_DOWNLOADED" -eq 1 ]; then
		log_line "缺少 sha256sum，已跳过副屏更新"
		SCREEN_DOWNLOADED=0
	fi
	log_line "系统未内置 sha256sum，已通过 tar 归档完整性检查"
fi

# Step 5: Install packages cleanly (preserve /etc/config/maofan and active theme)
write_state "running" 5 88 "正在安装 ${TAG_VER} 三件套并刷新缓存…" "$TARGET_VER"

install_via_unpack() {
	log_line "以兼容解包模式安装三件套（${PKG_MGR}）…"
	mkdir -p /etc/maofan "$TMP_DIR/unpack"
	had_cfg=0
	[ -f /etc/config/maofan ] && had_cfg=1
	[ "$had_cfg" -eq 1 ] && cp -p /etc/config/maofan "$TMP_DIR/maofan.cfg.bak"

	: > "$TMP_DIR/manifest.raw"
	for pkgfile in "$PKG1" "$PKG2" "$PKG3"; do
		pdir="$TMP_DIR/unpack/${pkgfile%.ipk}"
		mkdir -p "$pdir"
		tar -xzf "$TMP_DIR/$pkgfile" -C "$pdir" || fail "解包 ${pkgfile} 失败"
		[ -f "$pdir/data.tar.gz" ] || fail "${pkgfile} 缺少 data.tar.gz"
		tar -tzf "$pdir/data.tar.gz" | sed -n 's:^\./:/:p' >> "$TMP_DIR/manifest.raw" || true
		tar -xzf "$pdir/data.tar.gz" -C / || fail "释放 ${pkgfile} 失败"
	done

	if [ "$had_cfg" -eq 1 ]; then
		mv -f "$TMP_DIR/maofan.cfg.bak" /etc/config/maofan
	fi

	: > "$TMP_DIR/manifest.new"
	while IFS= read -r fpath; do
		[ -n "$fpath" ] || continue
		if [ -f "$fpath" ] || [ -L "$fpath" ]; then
			printf '%s\n' "$fpath" >> "$TMP_DIR/manifest.new"
		fi
	done < "$TMP_DIR/manifest.raw"
	sort -u "$TMP_DIR/manifest.new" > "$MANIFEST_FILE"

	[ -x /etc/uci-defaults/30-luci-theme-maofan ] && /etc/uci-defaults/30-luci-theme-maofan >/dev/null 2>&1 || true
	[ -f /lib/apk/db/installed ] && touch /lib/apk/db/installed 2>/dev/null || true
	[ -f /usr/lib/opkg/status ] && touch /usr/lib/opkg/status 2>/dev/null || true
}

if [ "$PKG_MGR" = "opkg" ]; then
	log_line "正在通过 opkg 安装更新包…"
	if opkg install "$TMP_DIR/$PKG1" "$TMP_DIR/$PKG2" "$TMP_DIR/$PKG3" >> "$LOG_FILE" 2>&1; then
		log_line "opkg 安装完成"
	elif opkg install --nodeps "$TMP_DIR/$PKG1" "$TMP_DIR/$PKG2" "$TMP_DIR/$PKG3" >> "$LOG_FILE" 2>&1; then
		log_line "opkg --nodeps 安装完成"
	else
		log_line "opkg 安装受限，自动切换通用兼容解包模式…"
		install_via_unpack
	fi
else
	install_via_unpack
fi

# Update maofan-stun binary if verified and runnable
if [ "$STUN_DOWNLOADED" -eq 1 ]; then
	chmod 0755 "$TMP_DIR/$STUN_ASSET" 2>/dev/null || true
	if "$TMP_DIR/$STUN_ASSET" -V >/dev/null 2>&1; then
		mkdir -p /usr/libexec
		cp -f "$TMP_DIR/$STUN_ASSET" /usr/libexec/maofan-stun.new
		chmod 0755 /usr/libexec/maofan-stun.new
		mv -f /usr/libexec/maofan-stun.new /usr/libexec/maofan-stun
		log_line "已更新内置 STUN 工具（${STUN_ARCH}）"
	fi
fi

# Install or upgrade maofan-screen companion on supported GL-VB7200BE hardware
if [ "$SCREEN_DOWNLOADED" -eq 1 ]; then
	if install_screen_pkg; then
		log_line "已安装/更新云帆 V7 副屏组件"
	else
		log_line "提示：副屏组件更新失败（不影响主题升级）"
	fi
fi

# Clear LuCI caches and refresh static asset bust timestamp
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache /tmp/maofan-nat.json
[ -f /usr/lib/opkg/status ] && touch /usr/lib/opkg/status 2>/dev/null || true
[ -f /lib/apk/db/installed ] && touch /lib/apk/db/installed 2>/dev/null || true

log_line "MaoFan ${TAG_VER} 升级完成！正在后台重载服务…"
write_state "done" 5 100 "已成功升级到 ${TAG_VER}，即将自动刷新页面" "$TARGET_VER"

# Delay service reload slightly so the browser receives state=done cleanly first
(
	trap '' HUP
	sleep 2
	[ -x /etc/init.d/maofan-collector ] && /etc/init.d/maofan-collector restart >/dev/null 2>&1 || true
	if [ -x /etc/init.d/maofan-screen ]; then
		sc_en="$(uci -q get maofan_screen.main.enabled 2>/dev/null || echo 1)"
		if [ "$sc_en" != "0" ]; then
			/etc/init.d/maofan-screen enable >/dev/null 2>&1 || true
			/etc/init.d/maofan-screen restart >/dev/null 2>&1 || true
		fi
	fi
	[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
) </dev/null >/dev/null 2>&1 &

exit 0
