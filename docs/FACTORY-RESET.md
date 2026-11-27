# Clean first-install reset

Hold the physical Reset button for 10 to less than 30 seconds, then release. Short presses of 0.4 to less than 10 seconds still reboot. Boot-held keys, bounce, failed reads and stuck holds do not reset.

Reset restores clean configuration at **192.168.50.1**. It removes saved passwords, SSH keys/host identity, custom Wi-Fi names and keys, PPPoE/VLAN settings, learned/custom lists, histories, logs and recovery backups. No old settings backup or automatic rollback is kept. Root starts without a password; SSH is enabled on LAN. Set a new root password after reconnecting.

WAN, SQM, Zapret and DoH start disabled. The label Wi-Fi key and RF calibration are read again from **this device's own factory storage**. Factory NAND regions are never written. Software returns to the installed firmware: add-ons installed from System > Software are removed and packages updated from Software go back to the firmware version (from the firmware file list `factory-files.json` and the firmware copies kept before the first Software change). Reset does not downgrade firmware.

Backup / Restore uses the same clean reset engine. Reviewing a web reset does not erase anything; Apply arms it and restarts. Uploaded backup restoration keeps its separate existing confirmation/rollback process.

The intent `/hg633-reset.pending` contains only operation metadata and a defaults hash. It survives cleanup of `/etc`; interrupted cleanup resumes before networking/services on the next boot. Generic defaults are validated before deletion. Symlinks are unlinked without following external targets. Unexpected mounts below reset data directories are refused; external USB storage is not erased.

Build `usr/share/hg633-routing/factory-defaults.json` with `tools/generate-factory-defaults.py` from an audited clean DATA seed, never a running root snapshot. This generated local input is hash-pinned in `main/required-local-files.json` and omitted from source Git. Release builds include it with the core model and system button/boot workers.

Validation: `tests/buttons/reset-policy-action.lua` covers 21 timing/action cases. `tests/factory-reset.lua` uses real ARM Lua/nixio in an isolated `/tmp/hg633-reset-test.*` tree to check preview ownership, refusal before erasure, restartable cleanup, credentials/list/backup removal, external symlink isolation, retained code/fake packets, blank-root/disabled-WAN defaults and target-label provisioning. The configured live board receives only read-only preflight/status checks; an actual destructive reset remains separate hardware validation.
