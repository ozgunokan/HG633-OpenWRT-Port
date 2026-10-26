#
# sqm-backfire - SQM-style traffic shaping (HTB + SFQ + IFB) for OpenWrt Backfire 10.03.1
#
# Put this directory into the buildroot as package/sqm-backfire,
# select it in "make menuconfig" (Network -> sqm-backfire) and build.
#
# The kernel must provide (built in or as modules):
#   NET_SCH_HTB NET_SCH_SFQ NET_SCH_INGRESS NET_CLS_U32 NET_CLS_ACT NET_ACT_MIRRED IFB
#

include $(TOPDIR)/rules.mk

PKG_NAME:=sqm-backfire
PKG_VERSION:=1.0
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/sqm-backfire
  SECTION:=net
  CATEGORY:=Network
  TITLE:=SQM-style traffic shaping (HTB + SFQ + IFB)
  DEPENDS:=+tc
  PKGARCH:=all
endef

define Package/sqm-backfire/description
  Smart queue management for kernels without fq_codel/cake (2.6.30):
  HTB shaper with SFQ leaves on egress, IFB redirect for ingress,
  u32 classification (ICMP, DNS, NTP, TCP ACKs, DSCP, port lists).
  Configured in /etc/config/sqm.
endef

define Package/sqm-backfire/conffiles
/etc/config/sqm
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/sqm-backfire/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/sqm-backfire $(1)/usr/sbin/sqm-backfire
	$(INSTALL_BIN) ./files/sqm-latency-test $(1)/usr/sbin/sqm-latency-test
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/sqm.config $(1)/etc/config/sqm
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/sqm.init $(1)/etc/init.d/sqm
	$(INSTALL_DIR) $(1)/etc/hotplug.d/iface
	$(INSTALL_DATA) ./files/sqm.hotplug $(1)/etc/hotplug.d/iface/50-sqm
endef

# on a running system enable the init script (inside an image build the rootfs step does it)
define Package/sqm-backfire/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || /etc/init.d/sqm enable
exit 0
endef

define Package/sqm-backfire/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] || {
	/etc/init.d/sqm stop
	/etc/init.d/sqm disable
}
exit 0
endef

$(eval $(call BuildPackage,sqm-backfire))
