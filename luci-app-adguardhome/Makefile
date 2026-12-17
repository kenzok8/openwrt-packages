# Copyright (C) 2018-2024 OpenWrt luci-app-adguardhome contributors
#
# This is free software, licensed under the Apache License, Version 2.0 .
#

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-adguardhome
PKG_MAINTAINER:=kenzok8
PKG_VERSION:=1.1
PKG_RELEASE:=3

LUCI_TITLE:=LuCI app for AdGuardHome
LUCI_PKGARCH:=all
LUCI_DEPENDS:=+ca-certs +curl +wget-ssl +luci-compat +PACKAGE_$(PKG_NAME)_INCLUDE_binary:adguardhome
LUCI_DESCRIPTION:=LuCI support for AdGuardHome

define Package/$(PKG_NAME)/config
config PACKAGE_$(PKG_NAME)_INCLUDE_binary
	bool "Include Binary File"
	default n
	help
	  When enabled, also pulls in the adguardhome binary package.
	  Disabled by default to avoid init.d/config name conflict with
	  the adguardhome package (uses lowercase init.d/adguardhome,
	  while this LuCI app uses /etc/init.d/AdGuardHome). The LuCI
	  app downloads the binary at runtime, so the package dependency
	  is only needed for offline / sysupgrade scenarios.
endef

PKG_CONFIG_DEPENDS:= CONFIG_PACKAGE_$(PKG_NAME)_INCLUDE_binary

define Package/luci-app-adguardhome/conffiles
/usr/share/AdGuardHome/links.txt
/etc/config/AdGuardHome
endef

define Package/luci-app-adguardhome/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	# Stop and disable the lowercase /etc/init.d/adguardhome that ships
	# with the adguardhome binary package, so it can not race the LuCI
	# app's /etc/init.d/AdGuardHome (issue #254).
	if [ -x /etc/init.d/adguardhome ] && [ -x /etc/init.d/AdGuardHome ]; then
		/etc/init.d/adguardhome stop    >/dev/null 2>&1
		/etc/init.d/adguardhome disable >/dev/null 2>&1
	fi
	/etc/init.d/AdGuardHome enable >/dev/null 2>&1
	enable="$(uci get AdGuardHome.AdGuardHome.enabled 2>/dev/null)"
	[ "$enable" = "1" ] && /etc/init.d/AdGuardHome reload >/dev/null 2>&1
	rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*
	rm -rf /tmp/luci-modulecache
	# This postinst replaces luci.mk's default one, which is what makes rpcd
	# load the new acl.d file. Without it the menu (acl-gated) stays hidden
	# until rpcd restarts for some other reason (#565).
	/etc/init.d/rpcd restart >/dev/null 2>&1
fi
exit 0
endef

define Package/luci-app-adguardhome/prerm
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	/etc/init.d/AdGuardHome disable >/dev/null 2>&1
	/etc/init.d/AdGuardHome stop >/dev/null 2>&1
	ucitrack_del() {
		local name="$1"
		local track="$(uci show ucitrack 2>/dev/null | grep -F "$name\." | head -1)"
		[ -n "$track" ] && uci -q del "$track" 2>/dev/null
	}
	ucitrack_del "AdGuardHome"
	[ -n "$(uci show ucitrack 2>/dev/null | grep -c 'AdGuardHome')" ] || true
	uci commit ucitrack 2>/dev/null
fi
exit 0
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
$(if $(filter luci-app-adguardhome,$(LUCI_BUILD_PACKAGES)),,$(eval $(call BuildPackage,luci-app-adguardhome)))
