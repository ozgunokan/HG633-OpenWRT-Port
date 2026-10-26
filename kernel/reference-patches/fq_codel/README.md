# fq_codel backport — OpenWrt Backfire (Linux 2.6.30)

Linux 3.5'te gelen `fq_codel` (Fair Queue CoDel) qdisc'inin OpenWrt Backfire 10.03.x'in
2.6.30 çekirdeğine ve Backfire'ın iproute2 2.6.29-1 `tc`'sine backport'u.

Çıkış noktası OpenWrt 12.09 (Attitude Adjustment) 3.3 yama seti:
`target/linux/generic/patches-3.3/040…046, 049` ve `package/iproute2/patches/210-add_codel.patch`.
Bu yamaların özgün halleri `reference/openwrt-12.09/` altında.

## İçerik

```
backfire/                                   → OpenWrt ağacının köküne kopyalanır
  target/linux/generic-2.6/patches-2.6.30/261-sched_fq_codel.patch   çekirdek yaması
  package/iproute2/patches/210-add_fq_codel.patch                     tc desteği
backfire-tree.patch                         → config-2.6.30 + kmod-sched (netsupport.mk)
src/                                        → yamaların ürettiği kaynaklar (okumak için)
  include/net/codel.h
  net/sched/sch_fq_codel.c
  tc/q_fq_codel.c
reference/openwrt-12.09/                    → 12.09'daki 3.3 yamaları (çıkış noktası)
tests/                                      → kullanıcı alanı davranış testi (run.sh)
```

## Kurulum (Backfire ağacında)

```sh
cd ~/backfire                    # OpenWrt Backfire kaynak ağacı
cp -r /yol/fq_codel-backfire/backfire/* .
patch -p1 < /yol/fq_codel-backfire/backfire-tree.patch

make menuconfig
#   Kernel modules → Network Support → kmod-sched        [M]
#   Base system / Network → iproute2 → tc                 [M] veya [*]
make target/linux/clean
make package/iproute2/clean
make V=99
```

Router üzerinde:

```sh
opkg install kmod-sched_*.ipk tc_*.ipk
insmod sch_fq_codel
tc qdisc add dev pppoe-wan root fq_codel
tc -s qdisc show dev pppoe-wan
```

### backfire-tree.patch ne yapıyor

* `target/linux/generic-2.6/config-2.6.30`: `# CONFIG_NET_SCH_FQ_CODEL is not set` ekler;
  yoksa yeni Kconfig sembolü build sırasında oldconfig sorusu çıkarır.
* `package/kernel/modules/netsupport.mk`: `CONFIG_NET_SCH_FQ_CODEL`'i `KernelPackage/sched`
  KCONFIG listesine ekler. Backfire'da bu paket `net/sched/*.ko` joker karakteriyle topladığı
  için `sch_fq_codel.ko` otomatik olarak kmod-sched'e girer (12.09'daki `sched-core`
  yaklaşımının aynısı). Ayrı bir kmod paketi bilerek tanımlanmadı: joker karakter yüzünden
  aynı .ko iki pakette olur ve opkg çakışması çıkar.

Yama Backfire 10.03'ün `netsupport.mk`'sine göre üretildi. 10.03.1'de bağlam tutmazsa elle
`CONFIG_NET_SCH_FIFO \` satırının altına `CONFIG_NET_SCH_FQ_CODEL \` eklemek yeterli.

## 2.6.30 için yapılan uyarlamalar

| 3.3/3.5'te olan | 2.6.30'da durum | Çözüm |
|---|---|---|
| `skb_flow_dissect()`, `net/flow_keys.h` (3.3) | yok | `fq_codel_flow_hash()`: IPv4/IPv6 adresleri + L4 port / ESP-AH SPI; IPv4 fragment'larda port yok |
| `struct Qdisc::limit` (3.5'te codel ile eklendi) | yok | limit `fq_codel_sched_data.limit` içinde; `sch_generic.h`'ye dokunulmadı |
| `qdisc_cb_private_validate()` | yok | `codel.h` içinde yerel `BUILD_BUG_ON` |
| `vzalloc()` (2.6.37) | yok | `vmalloc()` + `memset()` |
| `qdisc_bstats_update()` (2.6.37) | yok | açık kodlandı |
| `TCQ_F_CAN_BYPASS` (2.6.32) | yok | bypass mantığı çıkarıldı |
| `qdisc_skb_cb()`/`qdisc_pkt_len()` const skb alır | const almaz | codel yardımcıları const'suz skb alır |
| `rta_getattr_u32()` (iproute2 3.x) | yok | `RTA_DATA()` ile makro |

12.09 setinde olmayan, sonraki upstream sürümlerden alınan düzeltmeler:

* `->drop` artık akış indeksi değil düşürülen paketin uzunluğunu döndürüyor
  (upstream `fq_codel_qdisc_drop()`); 12.09 sürümü HTB/HFSC gibi üst qdisc'ler `->drop`
  çağırdığında yanlış değer döndürüyordu. Boş kuyrukta 0 döner.
* `->reset` kuyrukları doğrudan boşaltıyor; 12.09'daki `dequeue()` döngüsü reset sırasında
  `qdisc_tree_decrease_qlen()` çağırabiliyordu.
* CoDel zaman karşılaştırmaları işaretli taşma olmadan: `(s32)((a) - (b))`.
* Limit testi `<=` (limit N gerçekten N paket).

Davranış olarak aynı kalanlar: varsayılanlar (1024 akış, 10240 paket limit, quantum = MTU +
L2 başlık, target 5 ms, interval 100 ms, ECN açık), netlink ABI'si (TCA_FQ_CODEL_* numaraları
upstream ile birebir), sınıf/filtre desteği (`tc filter ... flowid` ve `skb->priority`).

## Kullanım notları

* **Arayüz seçimi:** Yerel dissector yalnızca `skb->protocol` IPv4/IPv6 olan paketleri akışlara
  ayırır. fq_codel'i mantıksal arayüze bağlayın (`pppoe-wan`, `eth0.1`, `ifb0`). Ham ethernet
  portuna bağlarsanız PPPoE oturumu veya VLAN etiketli trafik birkaç kovaya toplanır.
* **Şekillendirme ile:** fq_codel kendi başına hız sınırlamaz; kuyruk modemde birikiyorsa
  HTB/HFSC yaprağı olarak kullanın:
  ```sh
  tc qdisc add dev pppoe-wan root handle 1: htb default 10
  tc class add dev pppoe-wan parent 1: classid 1:10 htb rate 900kbit ceil 900kbit
  tc qdisc add dev pppoe-wan parent 1:10 fq_codel quantum 300 limit 600
  ```
  Düşük hızlarda (birkaç Mbit altı) `quantum 300` ve küçük `limit`, eski router'ların RAM'i için
  de daha uygundur. 1024 akış 32-bit hedefte ≈ 48 KB + 4 KB bellek tutar (akış başına 48 bayt); `flows` yalnızca oluşturulurken
  verilebilir.
* **Gelen yön:** ingress trafiği `ifb0`'a yönlendirip orada fq_codel kullanmak mümkün
  (`act_mirred` kmod-sched içinde). Ancak Backfire 10.03'te hazır bir `kmod-ifb` paketi yok ve
  `config-2.6.30`'da `CONFIG_IFB` kapalı; bunun için ayrıca bir kmod tanımı eklemek gerekir.

## Doğrulama

* **Yama uygulanabilirliği:** `261-sched_fq_codel.patch`, vanilla 2.6.30 + Backfire'ın
  `200-sched_esfq`, `201-jhash3`, `260-extend_pfifo_fast` yamaları üzerine temiz uygulanıyor
  (Backfire 2.6.30 yamalarından bu dosyalara dokunan tek yama `200-sched_esfq`).
  `210-add_fq_codel.patch`, iproute2 2.6.29-1 + Backfire'ın 000…120 yamaları üzerine temiz
  uygulanıyor. `backfire-tree.patch` Backfire 10.03 dönemi ağaca göre üretildi.
* **Derleme:** Gerçek 2.6.30 ağacına karşı x86_64 ve 32-bit MIPS (malta, little-endian) için
  modül derlendi; kodumuzdan uyarı yok. MIPS nesnesinin tek libgcc dışı bağımlılığı
  `__div64_32` (`do_div`), 2.6.30'da export edilmiş. Tüm dış semboller 2.6.30'da export ediliyor.
  `tc` (iproute2 2.6.29-1) `-Wall` ile uyarısız derlendi. Kconfig sembolü oldconfig'te tanınıyor.
* **Davranış testi (`tests/run.sh`):** gerçek `sch_fq_codel.c` + `codel.h`, sahte çekirdek
  API'leri ile ASan/UBSan altında: DRR adilliği, limit aşımında şişman akıştan düşürme ve
  `NET_XMIT_CN`, üst qdisc qlen düzeltmesi, CoDel düşürme takvimi (100 ms sonra ilk düşürme,
  sonra 100/√n ms), ECT paketlerde düşürme yerine CE işaretleme, `change` ile limit kırpma,
  reset, peek ve 200 bin adımlık rastgele fuzz (qlen/backlog/sızıntı değişmezleri).
* **Ek bilgi:** aynı çekirdek yaması 2.6.32 + Backfire esfq üzerine de temiz uygulanıyor ve
  uyarısız derleniyor (10.03.1 hedefleri için `patches-2.6.32/` altına kopyalanabilir;
  `config-2.6.32`'ye de aynı satır eklenmeli). Bu yalnızca derleme düzeyinde kontrol edildi.

**Test edilmeyenler:** gerçek bir Backfire imajıyla cihaz üzerinde boot ve trafik testi
yapılmadı; `tc` canlı bir fq_codel'e karşı çalıştırılamadı (sandbox çekirdeğinde fq_codel
yok). Derleme modern gcc ile yapıldı; OpenWrt'nin gcc 4.3/4.4 araç zinciriyle ilk build'de
uyarı çıkarsa bildirin.
