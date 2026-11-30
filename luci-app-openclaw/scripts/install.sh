#!/bin/sh
# ============================================================================
# OpenClaw LuCI 插件一键安装脚本（支持 OpenWrt 25.12 apk 与 24.10- opkg）
# 用法: sh -c "$(wget -qO- https://cdn.jsdelivr.net/gh/kenzok8/luci-app-openclaw@main/scripts/install.sh)"
# ============================================================================
set -e

REPO="kenzok8/luci-app-openclaw"
API_LATEST="https://api.github.com/repos/${REPO}/releases/latest"

_ok()   { echo "  [✓] $*"; }
_warn() { echo "  [!] $*"; }
_err()  { echo "  [✗] $*"; echo ""; exit 1; }

_download() {
	local url="$1" out="$2"
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --connect-timeout 15 --max-time 120 -o "$out" "$url" 2>/dev/null
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O "$out" "$url" 2>/dev/null
	else
		_err "未找到 curl 或 wget"
	fi
}

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║            OpenClaw LuCI 插件一键安装                       ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""

# ── 检查环境 ──
[ -f /etc/openwrt_release ] || _err "仅支持 OpenWrt / ImmortalWrt 系统"

PKG_MGR=""
if command -v apk >/dev/null 2>&1; then
	PKG_MGR="apk"
elif command -v opkg >/dev/null 2>&1; then
	PKG_MGR="opkg"
else
	_err "未找到 apk 或 opkg，仅支持 OpenWrt 系统"
fi

ARCH=$(uname -m)
DISTRIB=$(grep -o 'DISTRIB_DESCRIPTION="[^"]*"' /etc/openwrt_release 2>/dev/null | cut -d'"' -f2 || echo "OpenWrt")
_ok "系统: ${DISTRIB}"
_ok "架构: ${ARCH} (${PKG_MGR})"
echo ""

# ── 查询最新 Release 版本 ──
_warn "正在查询最新版本..."
META="/tmp/oc-release-$$.json"
_download "${API_LATEST}" "${META}" || _err "查询 GitHub Release 失败，请检查网络"

TAG=""
if command -v jsonfilter >/dev/null 2>&1; then
	TAG=$(jsonfilter -i "${META}" -e '@.tag_name' 2>/dev/null || true)
fi
if [ -z "${TAG}" ]; then
	TAG=$(sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "${META}" | head -1)
fi
rm -f "${META}"
[ -n "${TAG}" ] || _err "无法解析最新版本号，请稍后重试"
VER="${TAG#v}"
_ok "最新版本: ${TAG}"

# ── 下载安装包 ──
if [ "${PKG_MGR}" = "apk" ]; then
	ASSET="luci-app-openclaw-${VER}.apk"
	PKG_FILE="/tmp/luci-app-openclaw-${VER}-$$.apk"
else
	ASSET="luci-app-openclaw_${VER}_all.ipk"
	PKG_FILE="/tmp/luci-app-openclaw_${VER}_$$.ipk"
fi

PKG_URL="https://github.com/${REPO}/releases/download/${TAG}/${ASSET}"
_warn "正在下载 ${ASSET}..."
_download "${PKG_URL}" "${PKG_FILE}" || _err "下载失败: ${PKG_URL}"

SIZE=$(wc -c < "${PKG_FILE}" 2>/dev/null || echo 0)
[ "${SIZE}" -gt 5000 ] || { rm -f "${PKG_FILE}"; _err "下载文件无效 (${SIZE} 字节)，请稍后重试"; }
_ok "下载完成 ($(du -sh "${PKG_FILE}" 2>/dev/null | cut -f1))"

# ── 安装 ──
_warn "正在安装..."
if [ "${PKG_MGR}" = "apk" ]; then
	apk add --allow-untrusted "${PKG_FILE}" || { rm -f "${PKG_FILE}"; _err "安装失败，请查看上方错误信息"; }
else
	opkg update >/dev/null 2>&1 || true
	if ! opkg install --force-reinstall "${PKG_FILE}" 2>&1; then
		_warn "首次安装失败，尝试忽略依赖差异重装..."
		opkg install --force-reinstall --force-depends "${PKG_FILE}" || {
			rm -f "${PKG_FILE}"
			_err "安装失败，请查看上方错误信息"
		}
	fi
fi

rm -f "${PKG_FILE}"
rm -rf /tmp/luci-indexcache /tmp/luci-indexcache.* /tmp/luci-modulecache 2>/dev/null || true
/etc/init.d/rpcd reload >/dev/null 2>&1 || true

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  [OK] 安装完成！                                             ║"
echo "║                                                              ║"
echo "║  → LuCI → 服务 → OpenClaw                                   ║"
echo "║  → 在设置页填远端地址，或点 ⚙ → 源码安装（高级）             ║"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
