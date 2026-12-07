include $(TOPDIR)/rules.mk
PKG_NAME:=luci-app-maofan
PKG_VERSION:=1.2.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKGARCH:=all
include $(INCLUDE_DIR)/package.mk

define Package/luci-app-maofan
  SECTION:=luci
  CATEGORY:=LuCI
  TITLE:=Maofan app
  DEPENDS:=+luci-base +maofan-data
endef

define Build/Compile
endef

define Package/luci-app-maofan/install
	$(CP) ./root/. $(1)/
	$(INSTALL_DIR) $(1)/www
	$(CP) ./htdocs/. $(1)/www/
endef

define Package/luci-app-maofan/postinst
#!/bin/sh
[ -n "$$IPKG_INSTROOT" ] && exit 0
rm -f /tmp/luci-indexcache.*
/etc/init.d/rpcd reload >/dev/null 2>&1 || true
exit 0
endef

$(eval $(call BuildPackage,luci-app-maofan))
