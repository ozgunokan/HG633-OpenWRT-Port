# Physical reset button

GPIO25 is an active-low input; no mode/mux writes are used. The watcher starts through `hg633-web-start` after GPIO initialization. Release after 0.4 to less than 10 seconds reboots. Release after 10 to less than 30 seconds now performs a clean first-install reset. Holding at boot, invalid input, bounce and holds of 30 seconds or longer are ignored/cancelled.

See [clean reset scope, build inputs and validation](FACTORY-RESET.md). The former user-preserving defaults and `before-reset.tar.gz` backup are no longer used by the reset button. Uploaded backup restoration keeps its separate journal workflow.

Earlier hardware tests verified short/long recognition and an actual reboot. The new destructive reset is tested with real ARM Lua/nixio on isolated filesystem fixtures; no actual reset is triggered on the configured live board. `hg633-button --status` reports mode/events. `--test-start` refuses an existing normal watcher and never invokes reset/reboot actions.
