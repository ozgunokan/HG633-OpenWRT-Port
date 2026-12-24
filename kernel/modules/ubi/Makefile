obj-m += ubi.o

ubi-y += vtbl.o vmt.o upd.o build.o cdev.o kapi.o eba.o io.o wl.o scan.o
ubi-y += misc.o

ubi-$(CONFIG_MTD_UBI_DEBUG) += debug.o
ubi-y += gluebi.o

ccflags-y += -DCONFIG_MTD_UBI_GLUEBI=1 -DCONFIG_MTD_UBI_WL_THRESHOLD=4096 -DCONFIG_MTD_UBI_BEB_RESERVE=1
