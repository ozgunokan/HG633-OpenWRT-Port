# OpenWrt companion API (r35, extended in r36)

A router behind the HG633 (typically in DSL bridge mode, reaching the modem through the management VLAN) can read the modem status and keep its clock in sync with `luci-app-hg633` (https://github.com/ozgunokan/luci-app-HG633). The modem has no Internet of its own in bridge mode, so NTP cannot work there.

## Enabling

System > Administration > **OpenWrt Companion**: **Enable** creates a 32-hex access key in `/etc/hg633/companion/key`. **New key** replaces it, **Disable** deletes it. Without a key every API request is refused. The OpenWrt router stores only this key, never the root password.

## Requests

Both endpoints live outside the LuCI admin tree (no session). The key is sent as the HTTP Basic auth password (any user name) or as `Authorization: Bearer <key>`, with `GET` or `POST`; or as form field `key` with `POST`. Without a key the answer is HTTP 401 with `WWW-Authenticate: Basic realm="hg633api"`; a wrong key returns HTTP 403 `{"error":"Companion access denied"}`. A key in the URL query is always refused (403). Reachable from the LAN side only (the WAN firewall does not open port 80); in bridge mode that is the management VLAN.

Why Basic auth: OpenWrt's `uclient-fetch` sends POST bodies with `Transfer-Encoding: chunked`, which this uhttpd does not decode for CGI, and it resends only a `GET` after a 401 challenge. luci-app-hg633 therefore uses `uclient-fetch --user=hg633 --password=<key>` with `GET`, and passes `epoch` in the query.

`GET` or `POST /cgi-bin/luci/hg633api/status` returns:

- `api` (1 in r35, 2 from r36), `features` (r36: `snr`, `events`, `reboot`, `dslreset`, `update`), `release`, `kernel` (r36, `/proc/version`: picks the update package), `hostname`, `uptime`, `epoch`
- `clock`: `ntp` (NTP synced this boot), `set` (browser or companion set the clock)
- `wan`: `state` (`BRIDGED`, `CONNECTED`, ...), `uplink`, `dsl_mode`, `protocol`, `vlan`, `bridge_port`, `bridge_mgmt`, `bridge_mgmt_vid`; never PPPoE credentials
- `snr_target` (saved training target, `0` = Auto)
- `dsl` (overview: state, rates, mode, profile) and `dsl_groups` / `dsl_state` (the same rows as the DSL Statistics page)

`GET` or `POST /cgi-bin/luci/hg633api/time` with `epoch` (query or form) (Unix seconds) sets the clock unless NTP synchronized it this boot (`{"set":false,"reason":"ntp"}`) or it is already within 2 seconds (`"in-sync"`). The first set of a boot corrects the WAN/DSL event lines and logs `Clock set from the OpenWrt companion`. `last-good-epoch` is written to flash at most every 15 minutes.

## Actions (r36, `api` 2)

All with `GET` and the key like above. From r36 a failure inside an endpoint is answered with HTTP 200 and `{"error":"..."}` (r35: HTTP 500), because `uclient-fetch` discards the body of an error status; authentication failures stay 401/403.

- `snr`: `saved`, `runtime`, `state` (`IDLE`, `QUEUED`, `APPLYING`, `COMMITTED`, `FAILED`, ...) and `job_error` of the last change. `snr?target=N` (0 = Auto, 1-45) queues the change at once (the line retrains), returns `{id,state}`; follow it with `snr`.
- `events`: `{"lines":[...]}`, the last 200 lines of `/etc/hg633/wan-events/log` (oldest first).
- `reboot`: `{"rebooting":true}`, restarts after 2 s; refused while a network/update operation runs.
- `dslreset`: `{"restarting":true}`, resynchronizes the DSL line like Interfaces > WAN > Restart; needs the DSL WAN enabled.
- `update`: `{job, firmware, release}`. `update?action=install&port=N` (1024-65535): the modem downloads `channel.json`, `channel.sig` and the package named by the channel from `http://<caller IPv4>:N/` with busybox `wget` (a watchdog bounds stalled connections), checks the channel signature with the same key as the online update channel, requires a newer release than the installed one and the package for the running kernel, checks size and SHA256, stages and installs it like **Install update** on the firmware page (the modem restarts). The job runs in the background (`DOWNLOADING`, then `INSTALLING`, or `FAILED` with `error`). The caller never supplies hashes: everything is verified against the signed channel.

luci-app-hg633 (1.1.0) downloads the channel and package from GitHub on the router, serves them on port 8633 to the modem only (temporary firewall rule and `uhttpd`) and follows the job until the modem is back with the new release.

## Checks (2026-12-12, home device, r34 + r35 files)

Home test device (r34 plus these files), curl: no key 401 (GET and POST), key in the query 403 (GET and POST), wrong Basic key 403, Basic / Bearer / form POST with the key 200, PUT 405. From OpenWrt 24.10.8 (x86 VM) with luci-app-hg633: status 200 with DSL rows, time `set` then `in-sync`, wrong key reported as access denied. Enable / Disable / New key from the page; the admin tree still requires a LuCI login.

## Checks r36 (2026-12-12, home device, r35 + r36 controllers)

curl and luci-app-hg633 1.1.0 on OpenWrt 25.12.6 (x86 VM): `status` api 2 with `kernel`; `events`; `snr` status, `target=99` refused, `target=6` queued and failed with "Active VDSL PPPoE or DSL bridge profile required" (no DSL on the test device); `dslreset` refused (no DSL WAN); `reboot` (back after 67 s); `update?action=install&port=80` refused. Install through the router: with the installed release set to r34, the router fetched the r35 channel and package (local mirror), served them on 8633, the modem verified and installed r35, COMMITTED after about 90 s, companion key kept, firewall rule and `uhttpd` removed. A tampered `channel.json` failed signature verification; an unreachable port failed after about 32 s and released the lock. Not tested: SNR and DSL restart on a real DSL line.
