# Physical reset button

GPIO25 is an active-low input, physically verified on this HG633. No GPIO mode/mux writes are used. The watcher is started by hg633-web-start after the GPIO CLI/driver initialization; this also retains support on existing app-updated roots.

- Release after 0.4 to less than 10 seconds: journal-safe reboot request, sync and reboot -f. Concurrent network/settings/firmware work is refused.
- Release after 10 to less than 30 seconds: save a private settings backup at /etc/hg633/button-recovery/before-reset.tar.gz, validate defaults, stage through the existing settings recovery journal, and launch the existing apply worker. Only that exact physical-reset journal id is preconfirmed for the existing post-boot watcher; normal web restore confirmation stays unchanged.
- Holding at boot, input failures, bounce and a stuck hold of 30 seconds or longer do not reset. Release must stabilize for one second before a new press is armed. Actions occur on release, never while the key is held.

The existing reset defaults retain current Wi-Fi SSID/key, root credentials/SSH access and the fixed management address. WAN, LAN, firewall, DNS, SQM, Zapret, time, offload and theme use the existing defaults; PPPoE Internet settings can therefore be lost and must be restored/re-entered. This is a settings reset, not a NAND/DATA erase or a generic OpenWrt firstboot.

`lua /usr/sbin/hg633-button --status` shows the watcher mode and last event. `--test-start` starts the same recognizer without invoking action callbacks; an existing watcher is never silently switched from test to normal by a repeated --start. --test-start explicitly refuses a running NORMAL watcher, so it cannot falsely appear to have disabled real actions. Production boot uses --start (normal). Test mode is RAM-only and ends at reboot or deliberate service replacement. Events rotate within RAM; private backups, settings and raw client logs are not source artifacts.

On 2026-10-27 the actual device recognized 1.84-second REBOOT and 11.80-second RESET events in TEST mode, including RESET_READY while held. Twenty-one policy/action fixture checks passed in real device Lua, actual defaults validated, and a private pre-test backup was saved. A subsequent real REBOOT action returned SSH, the normal button watcher and the automatically mounted USB in 68.1 seconds. Current settings remained IDLE/unchanged. Real settings-reset/recovery was not executed; mains power cycling and physical USB reinsertion still need hardware qualification. DSL IP Internet remains unverified.
