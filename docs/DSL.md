# DSL saha testi v2 — 2026-10-27

[Tam saha kullanım notu](../tools/dsl-field/KULLANIM.md). Takılı USB kiti `dsl-field-v2-20261027` sürümüne güncellendi; hash ve öz testleri USB üzerinde geçti ve güvenle unmount edildi. Eski kit yedeği ve 128 eski sonuç dosyasının yol listesi korundu.

`start` → LED/kablo gözlemi → ShowTime sonrası `pppoe` → `stop` → sync/unmount. PPP/IPCP sonrası DNS, TCP, HTTP, sertifika doğrulamalı HTTPS ve çift yönlü başlık kaydı otomatik yapılır. PPP hesabı sihirbazda gizli girilir. HTTPS için saat doğru olmalı; LuCI Sync with browser internet olmadan kullanılabilir.

Önceki gerçek hatta ShowTime, PPP/PAP ve IPCP adres alımı başarılıydı. **DSL interneti ve v2 temizleme hâlâ gerçek hat doğrulaması bekliyor.** ARM/QEMU HTTP/TLS ve yanlış sertifika adı reddi, router loopback/AF_PACKET ve rota/temizleme fixture testleri geçti; bunlar gerçek DSL hattı başarısı değildir.

Soketler `ppp-dsltest` ile sınırlandırılır. İki sahipli /32 hedef rotası dışında normal WAN/default/DNS/LAN NAT değişmez. Capture IP/PPPoE/VLAN başlık metadatasıyla sınırlı; PAP/CHAP ve paket gövdesi kaydedilmez. Fixture kipleri yalnız loopback kullanır.

Temizleme boş ifname kullanan stok `--deletenetdev` yerine sahipliği doğrulanan açık VLAN/`dsl_field` adlarını ve XTM disable readback kontrolünü kullanır. Sahiplik değişirse silmez; eksik temizlik reboot gereği olarak raporlanır. Root down bırakılır; tek veri yolu denemesi/boot sınırı sürer. `ipcdrv` sıcak kaldırılmaz.

Repo'daki `tools/dsl-field` kaynak dizinidir, hazır USB kiti değildir. `required-local-files.json` yerel vendor/native girdileri tanımlar. Mevcut eşleşen araçlarla helper derlemek için:

```sh
python3 tools/dsl-field/build-netprobe.py --cc ~/hg633/hg633-sqm-review/musl/bin/musl-gcc --tls-prefix ~/hg633/hg633-doh-stage/build-state/prefix --output ./private/dsl-netprobe
```

Tam yerel kit için `python3 tools/dsl-field/package-v2.py /path/to/complete-kit --output /path/outside-kit/field-v2.zip` kullanılabilir. Farklı derleme hashleri ancak doğrulandıktan sonra güncellenir. Paketleme flash işlemi değildir. Ham saha kayıtları ve kişisel/vendor kit binary'leri GitHub'a eklenmez.


## DSL USB v3 review - 2026-10-27
Returned #49/v2 field evidence shows VDSL2 Annex B ShowTime, manual cable retrain and affirmative physical LED selftest; owned VLAN/child deletion, XTM disable and root-down cleanup completed without warnings. Latest PPP attempt produced no IPCP and an empty log with an early result. A first fork/exec ownership miss can prematurely end the old wait; unit tests reproduce that path, but the exact hardware cause is not proved. v3 adds bounded startup grace, launcher/pppd ownership, validated lease handling and ppp-process.json diagnostics. 18 ARM Lua wait/classification tests pass. No new live DSL/network test or reboot. DSL IP internet and root reuse remain unverified; the once-per-boot data-path guard remains. Raw field logs/accounts/IPs/captures are not committed. [Usage](../tools/dsl-field/KULLANIM.md).


## DSL LED coexistence / field kit v4 - 2026-10-27
The field test stopped the complete normal LED watcher, which could freeze Internet at its old state and leave WLAN dark. It now delegates only GPIO89 to an exact, live field `led-watch` process. The normal service keeps all other indicators current; model and per-pin failures are isolated. A stale/dead/foreign owner cannot retain the pin and cached state is cleared while delegated so release forces reconciliation. The v4 kit checks and installs the two reviewed LED source files when needed, preserving RAM backups; only the LED watcher restarts. No WAN/Wi-Fi/DSL configuration or network restart. 24 offline ARM Lua regressions plus the prior 18 PPP startup checks pass. Device SSH was unreachable; visible LEDs, live v4 DSL interaction and DSL IP internet remain unverified. GPIO mapping, kernel and factory RF data unchanged.


## USB automount and field v8 target qualification - 2026-10-27
Added a two-second USB-only block-device watcher independent of vendor hotplug/network readiness. First supported volume mounts at /mnt/hg633-usb, additional volumes at /mnt/usb/<device>; vfat/ext3/ext2 only. No formatting, fsck, autorun or NAND access. Existing/manual mounts and ejects are respected; busy removed mounts are not forced. Both boot and web/app startup retain the watcher. Actual FAT shortname=mixed mount, idempotent start and 20 injected policy checks passed on the device. Cold boot and physical unplug/replug remain unverified.
Field v8 ABI and all available target selftests now pass. Old BusyBox ash returns 2 for missing command, handled only with the not-found diagnostic in that negative test. The guide's original hash matched: FAT short-name case presentation, not changed content, caused the apparent mismatch. No integrity bypass, WAN/DSL restart, reboot or flash. Reviewed bounded.c and source/binary pins are included; native payload remains a required local input. DSL IP internet and physical Internet/WLAN LED fault remain unverified.


## Physical Internet/WLAN LED mapping correction - 2026-10-27
A WAN cable removal extinguished the LED labelled WLAN. An isolated GPIO79 blink was then physically identified as WLAN by the user. Corrected the front-panel mapping to Internet=GPIO88, WLAN=GPIO79, both active-low. Prior software labels were reversed; the pre-DSL photo fault is separate from the field watcher coexistence issue. Device service and companion policy, production source/hash records, LED regression fixtures and USB field diagnostic labels are kept consistent. Other LED pins and all WAN/Wi-Fi settings unchanged. Actual WAN-disconnect physical follow-up remains pending.

## Normal VDSL WAN qualified ? 2026-10-30

The new [DSL WAN path](DSL-WAN.md) passed public DNS/verified HTTPS, real Wi-Fi-client NAT, saved LuCI PPPoE/VLAN35 setup and automatic reboot reconnect. Historical v2?v8 notes above describe earlier evidence and do not imply those old field scripts contain the new CPU delivery rule. Fresh DATA installation remains unverified.
