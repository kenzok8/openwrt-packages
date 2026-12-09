#
# Vantage Tailscale: an optional add-on to the Vantage dashboard
# (luci-app-vantage). A provider tile (docs/TILES.md) with this router's
# tailnet as tailscaled reports it: its state, addresses, routes, exit
# node, home relay, warnings and the devices online. Read-only: a small
# service (vantage-tailnet, ucode under procd) runs as root, as OpenWrt's
# other services do, sends tailscaled's LocalAPI its one read request,
# the status, while someone looks at the tile, and publishes the ubus
# object vantage.tile.tailnet, which it answers from memory. Over that
# socket root could change Tailscale; the request is one constant and
# nothing a caller sends reaches it. Its own ACL group
# (vantage-tile-tailnet); no page, no setting, nothing written.
#
# This is free software, licensed under the GNU General Public License,
# version 3 or (at your option) any later version.
#

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-vantage-tailscale
PKG_VERSION:=1.3.3
PKG_RELEASE:=1
PKG_LICENSE:=GPL-3.0-or-later

LUCI_TITLE:=Vantage Tailscale tile
LUCI_DESCRIPTION:=Shows on the Vantage dashboard this router's Tailscale \
	state, as tailscaled reports it: its addresses, subnet routes, exit \
	node, DERP region, warnings and the devices online with their \
	addresses, never the login link or keys. A service running as root, \
	as OpenWrt's services do, asks tailscaled for its status and sends it \
	nothing else. Changes nothing of Tailscale's. Does not install \
	Tailscale.
# The service (/usr/libexec/vantage/tailnet) and its module
# (/usr/share/ucode/vantage/tailnet.uc) read tailscaled's socket,
# /var/run/tailscale/tailscaled.sock, and nothing else. tailscale is not a
# dependency: the tile says when tailscaled is not running, and a
# Tailscale installed another way (its own static build) works as well.
# luci-app-vantage pulls in ucode already; it is listed because the
# service needs it.
LUCI_DEPENDS:=+luci-app-vantage +ucode +ucode-mod-socket +ucode-mod-ubus +ucode-mod-uloop
# the dashboard of this release or a newer one: an older one draws no list
LUCI_EXTRA_DEPENDS:=luci-app-vantage (>=$(PKG_VERSION))
LUCI_PKGARCH:=all
LUCI_MAINTAINER:=anothaDev <10740588+anothaDev@users.noreply.github.com>
LUCI_URL:=https://github.com/anothaDev/luci-theme-vantage

PKG_PO_VERSION:=$(PKG_VERSION)-r$(PKG_RELEASE)

# The package's default scripts stop and disable the service before it
# goes, and its object goes with it. Then rpcd lets go of the tile's
# group, as luci.mk's postinst has it take one up: a hangup, as the
# traffic add-on's removal sends. None on an upgrade (opkg: "postrm
# upgrade"; apk runs none). Never one to ubusd: a second read of its
# rules, which a hangup makes, works from freed memory in the ubusd of
# OpenWrt 24.10 and 25.12.
define Package/luci-app-vantage-tailscale/postrm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	[ "$${1:-}" = upgrade ] || [ "$${PKG_UPGRADE:-}" = 1 ] || killall -HUP rpcd 2>/dev/null
}
exit 0
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
