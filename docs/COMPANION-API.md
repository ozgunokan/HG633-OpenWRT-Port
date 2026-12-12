# OpenWrt companion API (r35)

A router behind the HG633 (typically in DSL bridge mode, reaching the modem through the management VLAN) can read the modem status and keep its clock in sync with `luci-app-hg633` (https://github.com/ozgunokan/luci-app-HG633). The modem has no Internet of its own in bridge mode, so NTP cannot work there.

## Enabling

System > Administration > **OpenWrt Companion**: **Enable** creates a 32-hex access key in `/etc/hg633/companion/key`. **New key** replaces it, **Disable** deletes it. Without a key every API request is refused. The OpenWrt router stores only this key, never the root password.

## Requests

Both endpoints live outside the LuCI admin tree (no session) and accept only `POST` with form field `key`; a missing or wrong key returns HTTP 403 `{"error":"Companion access denied"}`. Keys in the URL query are not accepted. Reachable from the LAN side only (the WAN firewall does not open port 80); in bridge mode that is the management VLAN.

`POST /cgi-bin/luci/hg633api/status` returns:

- `api` (1), `release`, `hostname`, `uptime`, `epoch`
- `clock`: `ntp` (NTP synced this boot), `set` (browser or companion set the clock)
- `wan`: `state` (`BRIDGED`, `CONNECTED`, ...), `uplink`, `dsl_mode`, `protocol`, `vlan`, `bridge_port`, `bridge_mgmt`, `bridge_mgmt_vid`; never PPPoE credentials
- `snr_target` (saved training target, `0` = Auto)
- `dsl` (overview: state, rates, mode, profile) and `dsl_groups` / `dsl_state` (the same rows as the DSL Statistics page)

`POST /cgi-bin/luci/hg633api/time` with `epoch` (Unix seconds) sets the clock unless NTP synchronized it this boot (`{"set":false,"reason":"ntp"}`) or it is already within 2 seconds (`"in-sync"`). The first set of a boot corrects the WAN/DSL event lines and logs `Clock set from the OpenWrt companion`. `last-good-epoch` is written to flash at most every 15 minutes.

## Checks (2026-12-12, home device, r34 + r35 files)

Without key, wrong key and key in the query: 403. Status with key: 200 with DSL rows. Time: `in-sync` when already set; after removing the set marker the clock was set and logged. Enable / Disable / New key from the page; the admin tree still requires a LuCI login.
