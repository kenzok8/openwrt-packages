include $(TOPDIR)/rules.mk

PKG_NAME:=maofan-stun
PKG_VERSION:=1.1.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0

include $(INCLUDE_DIR)/package.mk

define Package/maofan-stun
  SECTION:=net
  CATEGORY:=Network
  TITLE:=MaoFan lightweight RFC 5780 STUN NAT probe
  URL:=https://github.com/huladabang/luci-theme-maofan
endef

define Package/maofan-stun/description
  Lightweight standalone C RFC 5780 dual-socket STUN NAT classifier
  used by MaoFan OpenWrt dashboard (luci-app-maofan / maofan-data).
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src/* $(PKG_BUILD_DIR)/
endef

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_CPPFLAGS) $(TARGET_LDFLAGS) \
		-Os -Wall -Wextra \
		-o $(PKG_BUILD_DIR)/maofan-stun $(PKG_BUILD_DIR)/maofan-stun.c
endef

define Package/maofan-stun/install
	$(INSTALL_DIR) $(1)/usr/libexec
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/maofan-stun $(1)/usr/libexec/maofan-stun
endef

$(eval $(call BuildPackage,maofan-stun))
