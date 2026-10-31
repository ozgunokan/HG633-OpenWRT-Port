# Durum — 2026-10-27

| Özellik | Durum / sınır |
| --- | --- |
| Kalıcı DATA | UBI/gluebi üzerinde JFFS2; MAIN bootstrap ayrı |
| Ethernet WAN | DHCP/static/PPPoE, VLAN 35 gerçek ONT üzerinde doğrulandı |
| LAN/DHCP | LAN2/LAN4/Wi-Fi; LAN3 ayrı kurtarma bağlantısı |
| Wi-Fi | 2.4/5 GHz, orijinal karta ait RF profili, ülke/güç/güvenlik/kanal genişliği UI |
| RPS | #49 üzerinde mevcut; mod 3 kontrollü testlerde kullanıldı |
| SQM | FQ-CoDel backport, HTB/IFB; günlük profil 90/45 Mbps |
| Donanım NAT | Kısıtlı LAN4 IPv4 TCP / Ethernet PPPoE VLAN 35 yolunda kontrollü testler; tüm arayüz/protokoller için genel offload iddiası yok |
| Software flow offload | Bu eski kernelde desteklenmiyor; RPS ile aynı özellik değil |
| Offload politikası | Automatic/Hardware/Disabled; Software desteklenmiyorsa seçilemez. SQM/Zapret ile uyumluluk korumaları var |
| Zapret | NAT sonrası eşleşen çift yönlü akışlarla autohostlist, öğrenme ve strateji UI; her site/operatör için garanti yok |
| DoH | TLS doğrulamalı motor, LAN cache ve DNS yönlendirmesi |
| LuCI | Interfaces/Wi-Fi/firewall/SQM/DSL, light/dark/auto tema, loglar, administration/NTP ve güncelleme/ayar yönetimi |
| LED | Internet gerçek WAN IP+rota+fiziksel linke; WLAN açık ve UP radyo durumuna bağlı. DSL/USB/Power korunuyor |
| Save / Save & Apply | 12 ayar bölümü için ortak RAM taslağı, sağ üst değişiklik listesi, Discard ve bağlantı sonrası otomatik onay; hata/ulaşılamama geri alması korunur |
| Loglar | RAM'de 128 KiB syslog ring; kernel/system görünümü, arama/yenileme/indirme |
| Sıcaklık | Ham değerin Fahrenheit kabul edilmesiyle °C gösterimi; sensör birimi kalibre/doğrulanmış değil |
| DSL | Gerçek VDSL hatta ShowTime, PPP/PAP ve IPCP adres alımı başarılı; IP internet erişimi henüz kanıtlanmadı |

## Ölçümler

LAN4 PPPoE: SQM kapalı 92.47/55.08 Mbps; SQM 90/45 açık 84.43/42.31 Mbps. SQM+Zapret+DoH birlikte üç ölçüm: 80.47/42.30, 83.93/42.51, 84.19/42.51 Mbps. Uzak Wi-Fi testinde orijinal 5 GHz RF profiliyle 93.1/54.3 Mbps görüldü. Farklı ortamda tekrarlanmalıdır; hız/ısı garantisi değildir.

## Kalan işler

1. DSL: gerçek hatta TCP/HTTP testi ve çift yönlü capture ile IP veri yolunu tamamlamak.
2. DSL saha betiğindeki açık ad/sahiplik kontrollü v2 temizlemeyi gerçek hatta doğrulamak; fixture testleri geçti, saha sonucu bekleniyor.
3. Genel ilk kurulum ve temiz makineden yeniden derleme akışını tamamlamak; kişisel base snapshot bağımlılığını kaldırmak.
4. Donanım NAT kapsamını/yeniden bağlantı ve uzun süreli kararlılığı genişletmek; SQM/Zapret güvenlik geçişlerini korumak.
5. Geliştirme bitince LAN3'ü normal LAN'a katma ve kurtarma erişimini yeniden tasarlama.
6. LED fiziksel geçişleri, soğuk açılış, yedek/restore, tema ve servis matrisini sürüm adayıyla yeniden doğrulamak.

Saha ve kullanıcı testleri ile statik kaynak testleri ayrı tutulur. Bir UI seçeneğinin görünmesi donanım desteğinin kanıtı değildir.


## Wi-Fi profile and DFS diagnostics - 2026-10-27
Owner-requested DFS-off default, non-DFS channel list, PA default and private per-board label seed input. Detailed behavior, migration limits, failure diagnostics and test evidence: [Wi-Fi notes](docs/WIFI.md). Automatic SLAVE label extraction remains unverified/unimplemented; no private key value/hash or generated firmware is published.


## Current Wi-Fi profile: DFS enabled - 2026-10-27
The owner reversed the earlier off request. Radar/CAC and all country-supported channels are enabled; there is no separate DFS toggle. Existing saved off fields and reset defaults normalize to enabled. Current device: PA/channel 48/80 MHz, driver disable_DFS=0 / CAC_enable=1. Browser checks cover the restored DFS list and 52/80 MHz. Earlier off notes are historical. See [Wi-Fi notes](WIFI.md).


## Automatic factory key and Ubuntu organization - 2026-10-27
Live factory key extraction now matches the owner label without printing it; fresh-seed-only adoption guards and existing-setting preservation are integrated. No current password change/reboot/flash. Ubuntu project files now live under ~/hg633; source/build/toolchain checks passed after migration. Actual fresh DATA install and DSL IP internet remain unverified. [Details](FACTORY-WIFI.md).


## Responsive light/dark login - 2026-10-27
Anonymous login now uses a centered card without dashboard sidebar spacing, mobile 16 px fields and 44 px buttons. Sixteen responsive light/dark cases plus auto-theme, focus and error checks passed with zero POSTs/exceptions. Authentication and saved settings unchanged. [Details](UI.md).


## DSL USB v3 review - 2026-10-27
Returned #49/v2 field evidence shows VDSL2 Annex B ShowTime, manual cable retrain and affirmative physical LED selftest; owned VLAN/child deletion, XTM disable and root-down cleanup completed without warnings. Latest PPP attempt produced no IPCP and an empty log with an early result. A first fork/exec ownership miss can prematurely end the old wait; unit tests reproduce that path, but the exact hardware cause is not proved. v3 adds bounded startup grace, launcher/pppd ownership, validated lease handling and ppp-process.json diagnostics. 18 ARM Lua wait/classification tests pass. No new live DSL/network test or reboot. DSL IP internet and root reuse remain unverified; the once-per-boot data-path guard remains. Raw field logs/accounts/IPs/captures are not committed. [Usage](../tools/dsl-field/KULLANIM.md).


## DSL LED coexistence / field kit v4 - 2026-10-27
The field test stopped the complete normal LED watcher, which could freeze Internet at its old state and leave WLAN dark. It now delegates only GPIO89 to an exact, live field `led-watch` process. The normal service keeps all other indicators current; model and per-pin failures are isolated. A stale/dead/foreign owner cannot retain the pin and cached state is cleared while delegated so release forces reconciliation. The v4 kit checks and installs the two reviewed LED source files when needed, preserving RAM backups; only the LED watcher restarts. No WAN/Wi-Fi/DSL configuration or network restart. 24 offline ARM Lua regressions plus the prior 18 PPP startup checks pass. Device SSH was unreachable; visible LEDs, live v4 DSL interaction and DSL IP internet remain unverified. GPIO mapping, kernel and factory RF data unchanged.


## USB automount and field v8 target qualification - 2026-10-27
Added a two-second USB-only block-device watcher independent of vendor hotplug/network readiness. First supported volume mounts at /mnt/hg633-usb, additional volumes at /mnt/usb/<device>; vfat/ext3/ext2 only. No formatting, fsck, autorun or NAND access. Existing/manual mounts and ejects are respected; busy removed mounts are not forced. Both boot and web/app startup retain the watcher. Actual FAT shortname=mixed mount, idempotent start and 20 injected policy checks passed on the device. Cold boot and physical unplug/replug remain unverified.
Field v8 ABI and all available target selftests now pass. Old BusyBox ash returns 2 for missing command, handled only with the not-found diagnostic in that negative test. The guide's original hash matched: FAT short-name case presentation, not changed content, caused the apparent mismatch. No integrity bypass, WAN/DSL restart, reboot or flash. Reviewed bounded.c and source/binary pins are included; native payload remains a required local input. DSL IP internet and physical Internet/WLAN LED fault remain unverified.


## Physical Internet/WLAN LED mapping correction - 2026-10-27
A WAN cable removal extinguished the LED labelled WLAN. An isolated GPIO79 blink was then physically identified as WLAN by the user. Corrected the front-panel mapping to Internet=GPIO88, WLAN=GPIO79, both active-low. Prior software labels were reversed; the pre-DSL photo fault is separate from the field watcher coexistence issue. Device service and companion policy, production source/hash records, LED regression fixtures and USB field diagnostic labels are kept consistent. Other LED pins and all WAN/Wi-Fi settings unchanged. Actual WAN-disconnect physical follow-up remains pending.


## Physical reset button - 2026-10-27
GPIO25 short/long press recognition physically verified in non-destructive test mode (1.84 / 11.80 s); 21 policy/action fixtures passed on the target Lua. Added normal watcher startup, short-release reboot and 10-second-release journalled settings reset with private backup and exact journal confirmation. Held-at-boot, debounce, stuck/input-failure and update-lock protections apply. Existing Wi-Fi/admin/management access is retained. Actual settings reset/recovery and physical power cycling remain untested; real reboot and service autostart were verified in the follow-up below. See [BUTTONS.md](BUTTONS.md).


Reset-button follow-up: the real reboot action completed; a new boot identity and SSH return were observed, with normal button watcher and USB mount automatically restored (68.1 s). Settings remained IDLE and were not reset. Actual settings reset/recovery, mains power cycling and physical USB reinsertion remain untested.


## Deferred network topology work - after DSL (user decision, 2026-10-27)
Priority: complete the DSL field/IP Internet qualification first. Port/VLAN and dynamic Interfaces work is deferred; no port, bridge or recovery-access changes are authorized by recording this item.

Planned scope:
- Configurable LAN1-LAN4 roles: LAN, WAN and management; preserve a reachable recovery path when repurposing LAN3.
- VLAN/device management using the actual Huawei CFE capabilities, including per-port tagged/untagged/off and PVID only where implemented and verified. This platform has no swconfig/switch0 backend; do not present an unimplemented switch matrix as working.
- Add/edit/delete logical interfaces and select supported devices/protocols instead of the current three fixed LAN/WAN/Management records.
- Make DHCP, firewall/NAT, SQM and hardware offload follow the selected topology, with validated apply/rollback and recovery.
- Example acceptance case: assign LAN3 as WAN with VLAN 35, without assuming the currently proven LAN1 PPPoE path automatically qualifies another port.

Keep the current LAN3 management role until this deferred work is taken up after DSL. This item records future work only.

## 2026-10-30: normal VDSL PPPoE WAN

Qualified VDSL/PTM VLAN35 PPPoE Internet with the scoped CFE DSL CPU rule, including a real Wi-Fi HTTPS client, LAN DNS and automatic reconnect after reboot. LuCI WAN now offers Ethernet or DSL/VDSL with the existing PPPoE/password/VLAN fields. [Scope and remaining limits](DSL-WAN.md). Configurable Ethernet roles/VLAN matrix/interfaces remain deferred.


## DSL bridge research ? 2026-10-31
Temporary LAN4/VDSL VLAN35 bridging returned matching ISP PPPoE discovery replies. Bridge management TCP access remains unresolved, so downstream PPP authentication and internet were not tested and no production bridge option is enabled. Automatic rollback and the restored routed internet path were verified. See [bridge research](DSL-BRIDGE-RESEARCH.md).

Bridge VLAN requirement: support untagged and tagged downstream output with a separate ISP-facing DSL VLAN. Tagged forwarding and VLAN translation remain unqualified; see [planned VLAN behavior](DSL-BRIDGE-RESEARCH.md#requested-bridge-vlan-behavior).
