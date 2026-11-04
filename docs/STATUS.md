# Durum â€” 2026-10-27

| Ã–zellik | Durum / sÄ±nÄ±r |
| --- | --- |
| KalÄ±cÄ± DATA | UBI/gluebi Ã¼zerinde JFFS2; MAIN bootstrap ayrÄ± |
| Ethernet WAN | DHCP/static/PPPoE, VLAN 35 gerÃ§ek ONT Ã¼zerinde doÄŸrulandÄ± |
| LAN / NAT / DHCP | LAN2/LAN3/LAN4/Wi-Fi; shared bridge recovery alias `192.168.0.100` |
| Wi-Fi | 2.4/5 GHz, orijinal karta ait RF profili, Ã¼lke/gÃ¼Ã§/gÃ¼venlik/kanal geniÅŸliÄŸi UI |
| RPS | #49 Ã¼zerinde mevcut; mod 3 kontrollÃ¼ testlerde kullanÄ±ldÄ± |
| SQM | FQ-CoDel backport, HTB/IFB; gÃ¼nlÃ¼k profil 90/45 Mbps |
| DonanÄ±m NAT | KÄ±sÄ±tlÄ± LAN4 IPv4 TCP / Ethernet PPPoE VLAN 35 yolunda kontrollÃ¼ testler; tÃ¼m arayÃ¼z/protokoller iÃ§in genel offload iddiasÄ± yok |
| Software flow offload | Bu eski kernelde desteklenmiyor; RPS ile aynÄ± Ã¶zellik deÄŸil |
| Offload politikasÄ± | Automatic/Hardware/Disabled; Software desteklenmiyorsa seÃ§ilemez. SQM/Zapret ile uyumluluk korumalarÄ± var |
| Zapret | NAT sonrasÄ± eÅŸleÅŸen Ã§ift yÃ¶nlÃ¼ akÄ±ÅŸlarla autohostlist, Ã¶ÄŸrenme ve strateji UI; her site/operatÃ¶r iÃ§in garanti yok |
| DoH | TLS doÄŸrulamalÄ± motor, LAN cache ve DNS yÃ¶nlendirmesi |
| LuCI | Interfaces/Wi-Fi/firewall/SQM/DSL, light/dark/auto tema, loglar, administration/NTP ve gÃ¼ncelleme/ayar yÃ¶netimi |
| LED | Internet gerÃ§ek WAN IP+rota+fiziksel linke; WLAN aÃ§Ä±k ve UP radyo durumuna baÄŸlÄ±. DSL/USB/Power korunuyor |
| Save / Save & Apply | 12 ayar bÃ¶lÃ¼mÃ¼ iÃ§in ortak RAM taslaÄŸÄ±, saÄŸ Ã¼st deÄŸiÅŸiklik listesi, Discard ve baÄŸlantÄ± sonrasÄ± otomatik onay; hata/ulaÅŸÄ±lamama geri almasÄ± korunur |
| Loglar | RAM'de 128 KiB syslog ring; kernel/system gÃ¶rÃ¼nÃ¼mÃ¼, arama/yenileme/indirme |
| SÄ±caklÄ±k | Ham deÄŸerin Fahrenheit kabul edilmesiyle Â°C gÃ¶sterimi; sensÃ¶r birimi kalibre/doÄŸrulanmÄ±ÅŸ deÄŸil |
| DSL | GerÃ§ek VDSL hatta ShowTime, PPP/PAP ve IPCP adres alÄ±mÄ± baÅŸarÄ±lÄ±; IP internet eriÅŸimi henÃ¼z kanÄ±tlanmadÄ± |

## Ã–lÃ§Ã¼mler

LAN4 PPPoE: SQM kapalÄ± 92.47/55.08 Mbps; SQM 90/45 aÃ§Ä±k 84.43/42.31 Mbps. SQM+Zapret+DoH birlikte Ã¼Ã§ Ã¶lÃ§Ã¼m: 80.47/42.30, 83.93/42.51, 84.19/42.51 Mbps. Uzak Wi-Fi testinde orijinal 5 GHz RF profiliyle 93.1/54.3 Mbps gÃ¶rÃ¼ldÃ¼. FarklÄ± ortamda tekrarlanmalÄ±dÄ±r; hÄ±z/Ä±sÄ± garantisi deÄŸildir.

## Kalan iÅŸler

1. DSL: gerÃ§ek hatta TCP/HTTP testi ve Ã§ift yÃ¶nlÃ¼ capture ile IP veri yolunu tamamlamak.
2. DSL saha betiÄŸindeki aÃ§Ä±k ad/sahiplik kontrollÃ¼ v2 temizlemeyi gerÃ§ek hatta doÄŸrulamak; fixture testleri geÃ§ti, saha sonucu bekleniyor.
3. Genel ilk kurulum ve temiz makineden yeniden derleme akÄ±ÅŸÄ±nÄ± tamamlamak; kiÅŸisel base snapshot baÄŸÄ±mlÄ±lÄ±ÄŸÄ±nÄ± kaldÄ±rmak.
4. DonanÄ±m NAT kapsamÄ±nÄ±/yeniden baÄŸlantÄ± ve uzun sÃ¼reli kararlÄ±lÄ±ÄŸÄ± geniÅŸletmek; SQM/Zapret gÃ¼venlik geÃ§iÅŸlerini korumak.
5. LAN3 normal LAN integration completed 2026-11-04; physical-client DHCP/RA and cold reboot remain unqualified. See [LAN3](LAN3.md).
6. LED fiziksel geÃ§iÅŸleri, soÄŸuk aÃ§Ä±lÄ±ÅŸ, yedek/restore, tema ve servis matrisini sÃ¼rÃ¼m adayÄ±yla yeniden doÄŸrulamak.

Saha ve kullanÄ±cÄ± testleri ile statik kaynak testleri ayrÄ± tutulur. Bir UI seÃ§eneÄŸinin gÃ¶rÃ¼nmesi donanÄ±m desteÄŸinin kanÄ±tÄ± deÄŸildir.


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

LAN3 joined the normal LAN on 2026-11-04; the recovery address moved to the shared bridge. The configurable VLAN matrix and arbitrary port-role editor remain deferred.

## 2026-10-30: normal VDSL PPPoE WAN

Qualified VDSL/PTM VLAN35 PPPoE Internet with the scoped CFE DSL CPU rule, including a real Wi-Fi HTTPS client, LAN DNS and automatic reconnect after reboot. LuCI WAN now offers Ethernet or DSL/VDSL with the existing PPPoE/password/VLAN fields. [Scope and remaining limits](DSL-WAN.md). Configurable Ethernet roles/VLAN matrix/interfaces remain deferred.


## DSL bridge research ? 2026-10-31
Temporary LAN4/VDSL VLAN35 bridging returned matching ISP PPPoE discovery replies. Bridge management TCP access remains unresolved, so downstream PPP authentication and internet were not tested and no production bridge option is enabled. Automatic rollback and the restored routed internet path were verified. See [bridge research](DSL-BRIDGE-RESEARCH.md).

Bridge VLAN requirement: support untagged and tagged downstream output with a separate ISP-facing DSL VLAN. Tagged forwarding and VLAN translation remain unqualified; see [planned VLAN behavior](DSL-BRIDGE-RESEARCH.md#requested-bridge-vlan-behavior).


## HG633 Software repository - 2026-10-31
System > Software retains the original OpenWrt Actions/Configuration and Installed/Available package interface. The signed v3 feed supplies eight real, individually versioned IPKs. Original ARM opkg installation/readback/independent removal passed in an offline root; live Update lists shows all eight Available rows. The initial UI check did not install IPKs; the follow-up enrolled all eight already-present components through real opkg after exact pre/post file verification and dry-run. All 59 installed entries now use plain, noninteractive Installed text. Production images seed matching opkg metadata only after payload verification; generic fresh installation remains unqualified. See [software feed](SOFTWARE-FEED.md), including the earlier test-wrapper memory incident and remaining RF first-install limit.

Per-board RF follow-up implemented on 2026-11-02: read the current board through the shared-master RO reader before radio initialization, with private per-boot cache binding and no donor-profile input. Live own-board RF/RAM comparison and synthetic clone/error tests passed; second-board/fresh DATA hardware validation remains pending. The label reader is separate; existing private-input firmware is not a generic public installer.


## SNR training target range - 2026-11-02
Extended the selectable software target to Auto and canonical 1..45 across UI, API, saved settings, CLI and native parser/baseline guard. Host/ARM parser/BE16 tests and 138 mocked lifecycle checks passed, including saved-45 startup and rollback to 45. Installed the matching DSL IPK without retraining; live HTML shows 46 options, rejects invalid values and retains saved/runtime 6. Targets 30/40/45 have not been live-line qualified; requested target and reported SNR remain distinct. See [SNR control](DSL-SNR-CONTROL.md).

## IPv6 feasibility - 2026-11-02
Read-only inspection confirmed IPv6 is disabled in the matching kernel and absent on the live device. PPP userspace has IPv6 option strings, but IPv6 tools, firewall and WAN/LAN lifecycle are not integrated. Current kernel lacks built-in symbols required by a normal modular IPv6 build. An isolated kernel/userspace candidate and later allowed hardware transition are needed; ISP IPv6 service is unverified. No live configuration change, module load, PPP reconnect or reboot was performed. See [IPv6 research](IPV6-RESEARCH.md).


## VDSL/PTM bridge implementation - 2026-11-03

LAN4 bridge is available through WAN settings with untagged or tagged output and separate provider/output VLANs. Actual WAN-model tests passed downstream PPP/IP, public DNS, HTTP and certificate-verified HTTPS for provider35/output35 and provider35/output100; untagged and downstream client forwarding also passed. Wi-Fi management and return to routed PPP were verified. No bridge-mode reboot qualification or ADSL/ATM claim is made. This supersedes the discovery-only bridge status above. See [bridge mode](DSL-BRIDGE.md).


## Owner DSL completion and IPv6 plan - 2026-11-03

The owner confirmed that training target20 raised the displayed SNR margin to about20 dB and reduced sync speed. This is owner-observed line evidence, without agent-captured before/after counters; targets30/40/45 remain unqualified. DSL work is complete for the owner's current scope. See [SNR field confirmation](DSL-SNR-CONTROL.md#owner-field-confirmation---2026-11-03).

The owner reports ISP IPv6 active on the home service. Next work is HG633 IPv6 integration and qualification with an Ethernet WAN uplink at home. IPv6 remains absent from the current maintained kernel/image; no new device change was made for this note. See [IPv6 next test](IPV6-RESEARCH.md#owner-provisioning-update-and-next-test---2026-11-03).
