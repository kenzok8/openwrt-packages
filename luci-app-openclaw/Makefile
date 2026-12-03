# luci-app-openclaw — OpenWrt LuCI plugin for OpenClaw AI Gateway
# 同时兼容 LuCI 24.10/25.12（JS view）与 18.06（Lua CBI），可直接编入 feeds 或 package/

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-openclaw
PKG_VERSION:=2026.12.03
PKG_RELEASE:=1

PKG_MAINTAINER:=kenzok8
PKG_LICENSE:=GPL-3.0
PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)

include $(INCLUDE_DIR)/package.mk

define Package/$(PKG_NAME)
	SECTION:=luci
	CATEGORY:=LuCI
	SUBMENU:=3. Applications
	TITLE:=OpenClaw AI Gateway
	DEPENDS:=+luci-compat +luci-base +curl +openssl-util
	PKGARCH:=all
endef

define Package/$(PKG_NAME)/description
	OpenWrt LuCI plugin for OpenClaw AI Gateway.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	if command -v po2lmo >/dev/null 2>&1 && [ -f ./po/zh_Hans/openclaw.po ]; then \
		po2lmo ./po/zh_Hans/openclaw.po $(PKG_BUILD_DIR)/openclaw.zh-cn.lmo; \
	fi
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/$(PKG_NAME)/conffiles
/etc/config/openclaw
endef

define Package/$(PKG_NAME)/install
	$(INSTALL_DIR) $(1)/etc/config $(1)/etc/init.d $(1)/etc/profile.d $(1)/etc/uci-defaults
	$(INSTALL_CONF) ./root/etc/config/openclaw $(1)/etc/config/openclaw
	$(INSTALL_BIN) ./root/etc/init.d/openclaw $(1)/etc/init.d/openclaw
	$(INSTALL_DATA) ./root/etc/profile.d/openclaw.sh $(1)/etc/profile.d/openclaw.sh
	$(INSTALL_BIN) ./root/etc/uci-defaults/99-openclaw $(1)/etc/uci-defaults/99-openclaw

	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./root/usr/bin/openclaw-env $(1)/usr/bin/openclaw-env

	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-openclaw.json $(1)/usr/share/luci/menu.d/luci-app-openclaw.json
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-openclaw.json $(1)/usr/share/rpcd/acl.d/luci-app-openclaw.json

	$(INSTALL_DIR) $(1)/usr/share/openclaw/ui/images $(1)/usr/share/openclaw/ui/lib
	$(INSTALL_BIN) ./root/usr/share/openclaw/luci-helper $(1)/usr/share/openclaw/luci-helper
	$(INSTALL_BIN) ./root/usr/share/openclaw/oc-config.sh $(1)/usr/share/openclaw/oc-config.sh
	$(INSTALL_BIN) ./root/usr/share/openclaw/oc-json.mjs $(1)/usr/share/openclaw/oc-json.mjs
	$(INSTALL_DATA) ./root/usr/share/openclaw/oc-lib.sh $(1)/usr/share/openclaw/oc-lib.sh
	$(INSTALL_BIN) ./root/usr/share/openclaw/web-pty.js $(1)/usr/share/openclaw/web-pty.js
	$(INSTALL_DATA) ./root/usr/share/openclaw/ui/index.html $(1)/usr/share/openclaw/ui/index.html
	$(INSTALL_DATA) ./root/usr/share/openclaw/ui/images/* $(1)/usr/share/openclaw/ui/images/
	$(INSTALL_DATA) ./root/usr/share/openclaw/ui/lib/* $(1)/usr/share/openclaw/ui/lib/
	printf '%s\n' '$(PKG_VERSION)' > $(1)/usr/share/openclaw/VERSION

	$(INSTALL_DIR) $(1)/www/luci-static/openclaw $(1)/www/luci-static/resources/view
	$(INSTALL_DATA) ./htdocs/luci-static/openclaw/logo.svg $(1)/www/luci-static/openclaw/logo.svg
	$(INSTALL_DATA) ./htdocs/luci-static/openclaw/icon_64.png $(1)/www/luci-static/openclaw/icon_64.png
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/openclaw.js $(1)/www/luci-static/resources/view/openclaw.js

	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/controller $(1)/usr/lib/lua/luci/model/cbi $(1)/usr/lib/lua/luci/view/openclaw
	$(INSTALL_DATA) ./luasrc/controller/openclaw.lua $(1)/usr/lib/lua/luci/controller/openclaw.lua
	$(INSTALL_DATA) ./luasrc/model/cbi/openclaw.lua $(1)/usr/lib/lua/luci/model/cbi/openclaw.lua
	$(INSTALL_DATA) ./luasrc/view/openclaw/*.htm $(1)/usr/lib/lua/luci/view/openclaw/

	if [ -f $(PKG_BUILD_DIR)/openclaw.zh-cn.lmo ]; then \
		$(INSTALL_DIR) $(1)/usr/lib/lua/luci/i18n; \
		$(INSTALL_DATA) $(PKG_BUILD_DIR)/openclaw.zh-cn.lmo $(1)/usr/lib/lua/luci/i18n/openclaw.zh-cn.lmo; \
	fi
endef

define Package/$(PKG_NAME)/postinst
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	[ -f /etc/uci-defaults/99-openclaw ] && ( . /etc/uci-defaults/99-openclaw ) && rm -f /etc/uci-defaults/99-openclaw
	rm -rf /tmp/luci-indexcache /tmp/luci-indexcache.* /tmp/luci-modulecache 2>/dev/null
	/etc/init.d/rpcd reload >/dev/null 2>&1 || true
fi
exit 0
endef

define Package/$(PKG_NAME)/postrm
#!/bin/sh
if [ -z "$${IPKG_INSTROOT}" ]; then
	rm -rf /tmp/luci-indexcache /tmp/luci-indexcache.* /tmp/luci-modulecache 2>/dev/null
fi
exit 0
endef

$(if $(filter $(PKG_NAME),$(LUCI_BUILD_PACKAGES)),,$(eval $(call BuildPackage,$(PKG_NAME))))
