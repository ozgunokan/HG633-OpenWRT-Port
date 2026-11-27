# HG633 add-ons

Optional packages that are not part of the firmware. They are published in a
separate signed catalog (`v3-ipv6-52-addons`) and installed from
System > Software. The core refuses add-on files under `etc/`, kernel modules
and paths outside each add-on's allowlist (`hg633addons.lua`).

| Add-on | Based on | Main changes |
| --- | --- | --- |
| hg633-nextdns | nextdns-hg633 1.0.0-4 (community build) | Waits for the br-lan address, health-checks every engine and drops DNAT for a dead engine instead of black-holing DNS, keeps NEXTDNS jumps ahead of the DoH redirect, rotates logs at 64 KB, CSRF via urltoken, no init.d (started by hg633-web-start). |
| hg633-cloudflared | cloudflared-kaynak (community build: cloudflared 2022.11.0, quick/token supervisor) | cloudflared 2026.11.2 rebuilt from source for the FPU-less ARMv7 and the 2.6.30 kernel (GOARM=5, `epoll_wait` runtime patch, HTTP/2 only; see CLOUDFLARED-BUILD.md). Token is write-only in LuCI and passed via the environment; refuses to start while root has no password; logs capped on the RAM disk; no uci/curl/jsonc dependencies, no Telegram (the original stored bot tokens in the package). |
| hg633-gecikme-haritasi | gecikme-haritasi 3.1.5-2 (community build) | Remote task poll 15 s -> 60 s, remote probe off by default with a warning, self-update/upload removed (updates come from the catalog), busybox `tr` fix (`[:space:]` corrupted "enabled"/"disabled"), entropy-aware curl wrapper with the DoH CA bundle, CSRF via urltoken. |

`curl.bin` is not stored here. It is rebuilt from curl 8.23.0 with the same
static mbedTLS prefix as `hg633-software-fetch` and pinned by hash when the
feed is built with `tools/build-addon-packages.py --binaries <dir>`.
