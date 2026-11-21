# Software listing and System Reboot

The old LuCI opkg parser calls its row callback for diagnostic and empty lines. These rows have no package name or version. The HG633 adapter now filters them before building the installed set or available/installed union, so they cannot crash the Software page with `table index is nil`. Installed-only packages remain visible under Available packages. Valid installed rows keep their disabled Installed indicator.

System now includes Reboot. Opening the page displays a form. An authenticated root POST with the session token requests a delayed reboot through the existing physical-button reboot worker. Settings/update locks prevent a competing reboot. The worker performs the existing sync/reboot sequence.

`tests/opkg-listing.lua` exercises the real legacy parser with empty lines, diagnostics, valid packages, installed-only packages and empty lists. `tests/reboot-page.lua` checks menu registration, POST/token validation, transaction locks and deferred worker selection with reboot execution replaced by a test stub. The new page is also compiled using the actual old ARM LuCI template parser. Device reboot validation is reported separately.

## Baseline inventory preservation

The clean configuration now retains the kirkwood architecture used by the 49 original base package records, alongside arm for the maintained HG633 components. Omitting it caused opkg to drop those records when writing status. The repair uses 51 public baseline package identities and restores only missing records whose existing control version/architecture and list marker match. Explicitly removed packages and custom versions are preserved. Live repair restored 49 missing records, returning the installed count to 59. Both Software tabs were checked. A real ARM opkg core installation also preserved all 59 records.

The Reboot view now renders only string warning messages, avoiding the Lua global error function when the warning is empty. Real template rendering covers empty, warning and reboot-requested states.

## Explicit reboot confirmation and automatic firmware completion

System Reboot first opens a review page. Only the authenticated Yes, reboot POST with its confirmation field starts the existing reboot worker. Cancel returns to the initial page. A real HTTP-confirmed reboot returned with a new boot identity and HTTP/SSH access in 64.8 seconds.

Firmware installation completes automatically after the expected kernel, every journaled payload checksum, routing startup and owned web-server process are verified. A startup helper uses the existing protected firmware commit API and watcher to finish the transaction and release its update lock. It waits for services for up to 120 seconds. Incorrect kernel, damaged payload or failed startup never requests a commit. The old engine retains recovery handling. The firmware page has no post-install Keep/Confirm step. These helper and view paths are delivered by the maintained IPKs and normal from49/from52 firmware packages, including updates of existing installations. No protected updater engine replacement is required.

Automatic finalization was tested in real ARM Lua against isolated journals, including existing journal commit, failure guards and idempotence. No additional firmware flash or full DATA installation was used for this maintenance.

The inventory migration also places Status before multiline Description fields, as required by the legacy opkg parser. Existing records are normalized without changing their status values. Regression testing now starts with 49 missing base records, repairs the real control metadata including multiline descriptions, and then runs an actual ARM core-package installation. All 59 records remain installed after that write.
