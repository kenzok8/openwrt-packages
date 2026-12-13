include $(TOPDIR)/rules.mk
PKG_NAME:=maofan-data
PKG_VERSION:=1.3.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKGARCH:=all
include $(INCLUDE_DIR)/package.mk

define Package/maofan-data
  SECTION:=luci
  CATEGORY:=LuCI
  TITLE:=MaoFan OpenWrt telemetry collector & backend
  DEPENDS:=+ucode +ucode-mod-fs +ucode-mod-ubus +ucode-mod-uci +rpcd
endef

define Build/Compile
endef

define Package/maofan-data/install
	$(CP) ./root/. $(1)/
	chmod 0755 \
		$(1)/etc/init.d/maofan-collector \
		$(1)/usr/libexec/maofan-run \
		$(1)/usr/libexec/maofan-upgrade.sh \
		$(1)/usr/libexec/rpcd/maofan
endef

define Package/maofan-data/conffiles
/etc/config/maofan
endef

define Package/maofan-data/postinst
#!/bin/sh
[ -n "$$IPKG_INSTROOT" ] && exit 0
rm -f /tmp/luci-indexcache.*
/etc/init.d/rpcd reload >/dev/null 2>&1 || true
/etc/init.d/maofan-collector enable >/dev/null 2>&1 || true
/etc/init.d/maofan-collector restart >/dev/null 2>&1 || true
exit 0
endef

define Package/maofan-data/prerm
#!/bin/sh
[ -n "$$IPKG_INSTROOT" ] && exit 0
/etc/init.d/maofan-collector stop >/dev/null 2>&1 || true
/etc/init.d/maofan-collector disable >/dev/null 2>&1 || true
rm -f /tmp/maofan-history.json /tmp/maofan-history.json.new
exit 0
endef

$(eval $(call BuildPackage,maofan-data))
