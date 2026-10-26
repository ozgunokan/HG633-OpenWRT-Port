# zapret v72.20260307 — OpenWrt Backfire (Linux 2.6.30) portu

remittor/zapret-openwrt v72.20260307 (bol-van/zapret v72, commit ef637c48) temel alınmıştır.

## Hangi paketi kuracağım

| Backfire hedefi (router) | Paket |
|---|---|
| ar71xx, atheros, ramips, ixp4xx (MIPS big-endian; TP-Link, Ubiquiti vb.) | `zapret_..._mips.ipk` |
| brcm47xx, brcm63xx (MIPS little-endian; WRT54GL, Asus WL-500 vb.) | `zapret_..._mipsel.ipk` |
| x86 | `zapret_..._i386.ipk` |
| ARMv7 / Cortex-A9 (Huawei HG633 vb.) | `zapret_..._armv7.ipk` |

Emin değilseniz: `cat /proc/cpuinfo` ve `opkg print-architecture`. Yanlış paketi kurarsanız postinst bunu söyler, zarar vermez.
Arayüz için ek olarak `luci-app-zapret_..._all.ipk`.

## Kurulum

Backfire'ın wget'i HTTPS desteklemez; ipk'leri bilgisayardan scp ile atın:

```
scp zapret_72.20260307-bf1_mips.ipk luci-app-zapret_72.20260307-bf1_all.ipk root@192.168.1.1:/tmp/
ssh root@192.168.1.1
opkg update
opkg install kmod-nfnetlink-queue kmod-ipt-conntrack-extra iptables-mod-conntrack-extra kmod-ipt-ipopt iptables-mod-ipopt
opkg install /tmp/zapret_72.20260307-bf1_mips.ipk /tmp/luci-app-zapret_72.20260307-bf1_all.ipk
/etc/init.d/zapret status
```

`opkg update` çalışmıyorsa (Backfire depo adresi artık geçersiz olabilir) aynı çekirdek modüllerini
archive.openwrt.org'daki Backfire 10.03 deposundan kendi hedefinize göre indirip ipk olarak kurun;
modüllerin firmware çekirdeğiyle aynı sürüm olması şarttır. Modüller firmware'e gömülüyse
`opkg install --force-depends ...` kullanın.

## Ayarlar

- Web: Services → Zapret (Ayarlar, Host listeleri)
- Dosya: `/etc/config/zapret` ; listeler: `/opt/zapret/ipset/*.txt`
- Komutlar: `/etc/init.d/zapret start|stop|restart|status|check`
- `check`: modülleri yükler ve nfqws parametrelerini çalıştırmadan doğrular.
- Log: `option log '1'` → `logread | grep nfqws`
- PPPoE vb. için WAN cihazı otomatik bulunur (`network.wan`); bulunamazsa `option wan_ifaces 'pppoe-wan'` yazın.

## Orijinal pakete göre farklar (neden gerekliydi)

1. **NFQUEUE yerine `-j QUEUE`**: Backfire çekirdeklerinde `xt_NFQUEUE` derlenmemiş, iptables 1.4.6'da
   `libxt_NFQUEUE` paketlenmemiş. `QUEUE` hedefi her zaman kuyruk 0'a gider; nfqws `--qnum=0` ile
   `kmod-nfnetlink-queue` üzerinden alır. `ip_queue` modülü yüklüyse kaldırılır (kuyruğu kapmasın diye).
2. **`--queue-bypass` yok** (2.6.39+ gerekir): nfqws çökerse web trafiği düşerdi. Bunun yerine bekçi
   betiği (`zapret-run.sh`) kuralları yalnızca nfqws ayaktayken tutar, çökünce anında kaldırıp yeniden
   başlatır; 5 hızlı çöküşten sonra vazgeçer.
3. **nfqws yaması** (`patches/100-linux-2.6.30-compat.patch`): `IP_NODEFRAG` (2.6.36+) desteklenmeyince
   ham soket tamamen açılamıyordu → artık uyarı verip devam ediyor. Eski çekirdekte var olmayan
   capability'ler için gereksiz hata satırları kesildi.
4. **Statik ikili**: nfqws musl ile tamamen statik derlendi; Backfire'ın uClibc 0.9.30'una bağımlı değil.
   Yeni syscall'lar (`statx`, `clock_gettime64` …) 2.6.30'da ENOSYS döner ve eski çağrılara düşülür.
5. **procd/nftables/fw4 yok**: klasik `rc.common` init, iptables mangle zincirleri (`zapret_out`, `zapret_in`).
   Backfire firewall yeniden başlatması mangle tablosuna dokunmaz; WAN `ifup` olunca kurallar yenilenir.
6. **LuCI**: orijinal JS arayüzü Backfire'ın LuCI 0.9/0.10'unda çalışmaz; Lua CBI ile yeniden yazıldı.

## Sınırlamalar

- Yalnızca IPv4. (Backfire'da IPv6 varsayılan olarak yok.)
- `ipfrag1/ipfrag2` saldırı modları 2.6.30'da conntrack birleştirmesi nedeniyle çalışmayabilir.
- tpws, ipset tabanlı filtreleme, blockcheck.sh ve otomatik güncelleyici taşınmadı.
- Varsayılan strateji remittor paketindekiyle aynıdır; sağlayıcınıza göre `NFQWS_OPT` ayarı gerekebilir.

## Kaynaktan yeniden üretme

Arşivde her şey hazır: `upstream/zapret-ef637c48-patched` (yama uygulanmış bol-van/zapret),
`upstream/libs` (zlib, libmnl 1.0.5, libnfnetlink 1.0.2, libnetfilter_queue 1.0.5).

```
pip install ziglang
cd zapret-backfire
ZSRC=$PWD/upstream/zapret-ef637c48-patched LIBSRC=$PWD/upstream/libs OUT=$PWD/bin sh build-static.sh   # bin/{mips,mipsel,i386,armv7}/
sh mkipk.sh   # ipk/  (listeler: lists/, fake dosyalar: upstream/.../files/fake)
```

