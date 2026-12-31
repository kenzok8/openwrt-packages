#
# Copyright (C) 2026 LxinWrt
#
# This is free software, licensed under the Apache License, Version 2.0 .
#

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-theme-lxinwrt
PKG_VERSION?=1.0.0
PKG_RELEASE?=1

PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=LxinWrt

LUCI_TITLE:=LxinWrt Theme
LUCI_DEPENDS:=+luci-base
LUCI_PKGARCH:=all
LUCI_MAINTAINER:=LxinWrt
LUCI_MINIFY_CSS:=0
LUCI_MINIFY_JS:=0

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
