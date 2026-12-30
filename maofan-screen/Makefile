include $(TOPDIR)/rules.mk

PKG_NAME:=maofan-screen
PKG_VERSION:=1.3.6
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0

include $(INCLUDE_DIR)/package.mk

define Package/maofan-screen
  SECTION:=luci
  CATEGORY:=LuCI
  TITLE:=MaoFan native OLED/IPS screen companion for GL.iNet GL-VB7200BE
  URL:=https://github.com/huladabang/luci-theme-maofan
  DEPENDS:=+maofan-data
endef

define Package/maofan-screen/description
  Ultra-lightweight native C framebuffer companion display for GL.iNet GL-VB7200BE
  (172x320 ST7789P3 + CST353X touch), reusing MaoFan real-time metrics with zero
  extra polling overhead.
endef

define Package/maofan-screen/conffiles
/etc/config/maofan_screen
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src/* $(PKG_BUILD_DIR)/
endef

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) -Os -Wall -Wextra -o $(PKG_BUILD_DIR)/maofan-screen $(PKG_BUILD_DIR)/maofan-screen.c -lm
endef

define Package/maofan-screen/install
	$(INSTALL_DIR) $(1)/usr/libexec $(1)/etc/init.d $(1)/etc/config
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/maofan-screen $(1)/usr/libexec/maofan-screen
	$(INSTALL_BIN) ./root/etc/init.d/maofan-screen $(1)/etc/init.d/maofan-screen
	$(INSTALL_CONF) ./root/etc/config/maofan_screen $(1)/etc/config/maofan_screen
endef

define Package/maofan-screen/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT:-}" ] && exit 0
case "$$(uname -m 2>/dev/null || true)" in
  aarch64|arm64) ;;
  *) exit 0 ;;
esac
/etc/init.d/maofan-screen enable >/dev/null 2>&1 || true
/etc/init.d/maofan-screen restart >/dev/null 2>&1 || true
exit 0
endef

define Package/maofan-screen/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT:-}" ] && exit 0
if [ "$$1" = upgrade ]; then
  MAOFAN_SCREEN_RESTARTING=1 /etc/init.d/maofan-screen stop >/dev/null 2>&1 || true
else
  /etc/init.d/maofan-screen stop >/dev/null 2>&1 || true
  /etc/init.d/maofan-screen disable >/dev/null 2>&1 || true
fi
exit 0
endef

$(eval $(call BuildPackage,maofan-screen))
