#
# luci-app-sqm-backfire - LuCI 0.10 page (Network -> SQM) for sqm-backfire
# Licensed under the Apache License, Version 2.0
#
# Put this directory into the buildroot as package/luci-app-sqm-backfire,
# select it in "make menuconfig" (LuCI -> Applications) and build.
#

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-sqm-backfire
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-sqm-backfire
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=SQM configuration page (Network -> SQM)
  DEPENDS:=+sqm-backfire
  PKGARCH:=all
endef

define Package/luci-app-sqm-backfire/description
  LuCI 0.10 front end for sqm-backfire: speeds, link layer,
  classification ports and live qdisc statistics.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/luci-app-sqm-backfire/install
	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/controller
	$(INSTALL_DATA) ./files/luasrc/controller/sqm.lua $(1)/usr/lib/lua/luci/controller/sqm.lua
	$(INSTALL_DIR) $(1)/usr/lib/lua/luci/model/cbi
	$(INSTALL_DATA) ./files/luasrc/model/cbi/sqm.lua $(1)/usr/lib/lua/luci/model/cbi/sqm.lua
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/root/etc/uci-defaults/luci-app-sqm-backfire $(1)/etc/uci-defaults/
endef

define Package/luci-app-sqm-backfire/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	( . /etc/uci-defaults/luci-app-sqm-backfire ) && rm -f /etc/uci-defaults/luci-app-sqm-backfire
}
exit 0
endef

$(eval $(call BuildPackage,luci-app-sqm-backfire))
