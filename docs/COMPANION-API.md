# OpenWrt companion API (r35)

A router behind the HG633 (typically in DSL bridge mode, reaching the modem through the management VLAN) can read the modem status and keep its clock in sync with `luci-app-hg633` (https://github.com/ozgunokan/luci-app-HG633). The modem has no Internet of its own in bridge mode, so NTP cannot work there.

## Enabling

System > Administration > **OpenWrt Companion**: **Enable** creates a 32-hex access key in `/etc/hg633/companion/key`. **New key** replaces it, **Disable** deletes it. Without a key every API request is refused. The OpenWrt router stores only this key, never the root password.

## Requests

Both endpoints live outside the LuCI admin tree (no session). The key is sent as the HTTP Basic auth password (any user name) or as `Authorization: Bearer <key>`, with `GET` or `POST`; or as form field `key` with `POST`. Without a key the answer is HTTP 401 with `WWW-Authenticate: Basic realm="hg633api"`; a wrong key returns HTTP 403 `{"error":"Companion access denied"}`. A key in the URL query is always refused (403). Reachable from the LAN side only (the WAN firewall does not open port 80); in bridge mode that is the management VLAN.

Why Basic auth: OpenWrt's `uclient-fetch` sends POST bodies with `Transfer-Encoding: chunked`, which this uhttpd does not decode for CGI, and it resends only a `GET` after a 401 challenge. luci-app-hg633 therefore uses `uclient-fetch --user=hg633 --password=<key>` with `GET`, and passes `epoch` in the query.

`GET` or `POST /cgi-bin/luci/hg633api/status` returns:

- `api` (1), `release`, `hostname`, `uptime`, `epoch`
- `clock`: `ntp` (NTP synced this boot), `set` (browser or companion set the clock)
- `wan`: `state` (`BRIDGED`, `CONNECTED`, ...), `uplink`, `dsl_mode`, `protocol`, `vlan`, `bridge_port`, `bridge_mgmt`, `bridge_mgmt_vid`; never PPPoE credentials
- `snr_target` (saved training target, `0` = Auto)
- `dsl` (overview: state, rates, mode, profile) and `dsl_groups` / `dsl_state` (the same rows as the DSL Statistics page)

`GET` or `POST /cgi-bin/luci/hg633api/time` with `epoch` (query or form) (Unix seconds) sets the clock unless NTP synchronized it this boot (`{"set":false,"reason":"ntp"}`) or it is already within 2 seconds (`"in-sync"`). The first set of a boot corrects the WAN/DSL event lines and logs `Clock set from the OpenWrt companion`. `last-good-epoch` is written to flash at most every 15 minutes.

## Checks (2026-12-12, home device, r34 + r35 files)

Home test device (r34 plus these files), curl: no key 401 (GET and POST), key in the query 403 (GET and POST), wrong Basic key 403, Basic / Bearer / form POST with the key 200, PUT 405. From OpenWrt 24.10.8 (x86 VM) with luci-app-hg633: status 200 with DSL rows, time `set` then `in-sync`, wrong key reported as access denied. Enable / Disable / New key from the page; the admin tree still requires a LuCI login.
