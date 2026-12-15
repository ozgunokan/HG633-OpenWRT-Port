# hg633-addon-adblock build

Catalog-defined add-on (r32+, `v3-ipv6-52-extra`). Two native files are
taken from `--binaries` (see `addon.json`), both built from source:

* `hg633-adblockd` from `src/hg633-adblockd.c` (this folder), with the musl
  toolchain used for `hg633-software-fetch`:

  ```sh
  musl-gcc -std=gnu99 -Os -march=armv7-a -mfloat-abi=soft \
    -ffunction-sections -fdata-sections -Wall -Wextra -Werror \
    src/hg633-adblockd.c -o hg633-adblockd -static -Wl,--gc-sections -s
  ```

  The C source is the reference; the binary is about 50 KB.
* `curl`: the static curl 8.23.0 with mbedTLS of the add-ons
  (`components/addons/CURL-BUILD.md`), used for the HTTPS list download
  with the firmware CA bundle (`/usr/share/hg633-doh/ca-certificates.crt`).

Why a separate filter: dnsmasq 2.55 on this router matches `addn-hosts`
names exactly (no subdomains) and checks every `server=/domain/` entry for
each query. `hg633-adblockd` keeps the domains in one string arena with a
hash index (about 30 bytes per domain; HaGeZi Light, 91 000 domains, uses
about 3 MB RSS on the HG633) and checks the query name and each parent
domain. Blocked names get NXDOMAIN; other queries go unchanged to the
router DNS (127.0.0.1:53), so DoH, NextDNS and the dnsmasq cache still apply.

Runtime: LAN DNS for the router address is redirected (nat PREROUTING,
chain `HG633_ADBLOCK`, kept first) to port 5391 only while the filter answers
a health query; otherwise the redirect is removed and DNS goes to the router
directly. With the hg633-doh DNS redirect on, all LAN DNS is filtered. IPv6
DNS and TCP DNS are not filtered. Guest Wi-Fi has its own DNS and is not
filtered.
