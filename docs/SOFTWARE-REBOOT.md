# Software listing and System Reboot

The old LuCI opkg parser calls its row callback for diagnostic and empty lines. These rows have no package name or version. The HG633 adapter now filters them before building the installed set or available/installed union, so they cannot crash the Software page with `table index is nil`. Installed-only packages remain visible under Available packages. Valid installed rows keep their disabled Installed indicator.

System now includes Reboot. Opening the page displays a form. An authenticated root POST with the session token requests a delayed reboot through the existing physical-button reboot worker. Settings/update locks prevent a competing reboot. The worker performs the existing sync/reboot sequence.

`tests/opkg-listing.lua` exercises the real legacy parser with empty lines, diagnostics, valid packages, installed-only packages and empty lists. `tests/reboot-page.lua` checks menu registration, POST/token validation, transaction locks and deferred worker selection with reboot execution replaced by a test stub. The new page is also compiled using the actual old ARM LuCI template parser. Device reboot validation is reported separately.

## Baseline inventory preservation

The clean configuration now retains the kirkwood architecture used by the 49 original base package records, alongside arm for the maintained HG633 components. Omitting it caused opkg to drop those records when writing status. The repair uses 51 public baseline package identities and restores only missing records whose existing control version/architecture and list marker match. Explicitly removed packages and custom versions are preserved. Live repair restored 49 missing records, returning the installed count to 59. Both Software tabs were checked. A real ARM opkg core installation also preserved all 59 records.

The Reboot view now renders only string warning messages, avoiding the Lua global error function when the warning is empty. Real template rendering covers empty, warning and reboot-requested states.
