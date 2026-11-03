# HG633 IPv6 userspace candidates (for kernel #50), Claude build, 2026-11-04

**Status: all four components were built as static ARM binaries and validated as far as is
possible without the device. Nothing has been tested on HG633 hardware.**

Safety and scope:

- The router was not contacted, flashed or rebooted.
- These were not modified: the kernel candidate, the production files, the existing
  `ip`/`tc`/`iptables` binaries, and the established SQM and firewall trees.
- Nothing was installed on Ubuntu.
- All work happened in the new directory `~/hg633/hg633-ipv6-userspace-claude` on the VM.
- **The binaries stay private on the VM** (`out/`, mode 0700). This folder contains only
  sources, patches, scripts, logs and reports.
- The initial delivery reported an AGENTS access restriction. The owner later supplied access; repository maintenance is authorized. Codex independently reviewed the deliverables, verified native hashes/static ELF properties and reran the50 parser/config and ABI checks. Sources are maintained here; no device installation is implied.

## 1. Outcome per component

| component | source (exact) | VM path (private) | stripped size | SHA-256 (stripped) | result |
|---|---|---|---:|---|---|
| odhcp6c | openwrt/odhcp6c `10a52220aec9d45803518d8cc4d63e552484ed61` + libubox `a396f38a8568a1d670c240465cd8d24fdfdf6463` (md5.c only) | `out/odhcp6c` | 124 744 | `8aa2f29333ed3755b32e997dd1f197507255ab16c1633e59a5aa21a4663c8e4f` | built with upstream `-Werror` flags, **no source change** |
| radvd 2.20 | `radvd-2.20.tar.xz` sha256 `25d2960f…48dcd` | `out/radvd` | 162 072 | `21638b4f1493b44b2572551902d8cdefef47a5a541ec7367adddad6448c035c4` | built; **2.6.30 ppoll fix required** (§3) |
| radvdump 2.20 | same | `out/radvdump` | 66 864 | `f6b0be5abb94917e503d57b3fa955eb4ec303f85c200d32d11ba248210d1fb2e` | built (diagnostic tool) |
| ip6tables 1.4.6 | `iptables-1.4.6.tar.bz2` sha256 `6e732798…96d72a4` | `out/ip6tables-multi` | 158 512 | `2174695d786e1eddc3eb7a6514bd6a3fda1dd7dc9a6ca7fe03d7a64fd5db4d7f` | built, extensions **statically linked**, legacy ABI identical to kernel |
| iproute2 2.6.29-1 `ip` | `iproute2-2.6.29-1.tar.bz2` sha256 `13ffb0ff…83fb9b` | `out/ip` | 244 200 | `47d3ec88fcde9c135071c0f986dcd49eb0381c0edbacc0863f7c477b6bc48dc6` | built; **must be invoked as `ip`** (§5) |

Other outputs on the VM:

- Unstripped copies are in `out/*.debug`. Their hashes are in `manifest.json`.
- Test-only radvd variants are in `tests/`. They are not deliverables.
- odhcp6c, ip6tables and ip came out byte-identical across two independent clean builds. The
  radvd relink is checked against the installed file.

All five binaries share these properties (`manifest.json`):

- `ELF 32-bit LSB executable, ARM, EABI5, statically linked`;
- no `PT_INTERP` and no dynamic section;
- `Version5 EABI, soft-float ABI`, `Tag_CPU_arch: v5T`. This is the toolchain default; it runs on
  the ARMv7 SD5610.
- Toolchain: `arm-linux-gnueabi-gcc 11.4.0` + musl 1.1.24 static (`hg633-sqm-review/musl`),
  binutils 2.38.

Evidence that this toolchain and libc run on the device kernel: production `usr/sbin/hg633-tc`
(sha256 `9802d490…7df4`, the same musl 1.1.24 static toolchain) is listed in
`hg633-main-current/sqm-dependencies.json` as deployed on MAIN with the #47 2.6.30 kernel.

## 2. Reproduce

The kit is in this folder. Copy it to the VM (for example into `/tmp/hg633-userspace-kit/`) and
run:

```
python3 build-ipv6-userspace-claude.py all   # prepare, odhcp6c, radvd, ip6tables, ip, manifest
python3 test-ipv6-userspace-claude.py        # parser tests, audits, netns lab -> meta/validation.json
```

`prepare` does the following:

- re-verifies every pin: git commit and tree, and the archive SHA-256;
- extracts the inputs with member checks;
- uses only local inputs (no network).

The script also:

- refuses to run when another build is active in the work area (lock file and process scan);
- starts each component from a fresh copy;
- logs every compiler command line (`build-logs/*.log`, `V=1`).

`source-inputs.json` and `toolchain.json` record all pins and tool versions.

Linux UAPI headers come from a dedicated directory. It contains only the `linux/`, `asm/` and
`asm-generic/` symlinks to the Ubuntu `linux-libc-dev-armel-cross 5.15` headers, so glibc
headers are never visible to musl (unlike the old `-idirafter /usr/arm-linux-gnueabi/include`).
Compiling against newer UAPI headers proves nothing about 2.6.30 runtime support; §3 audits that
separately.

Local source changes (`patches/`), all exact-byte with expected match counts:

| file | why |
|---|---|
| `radvd.patch`, `includes.h` | The cause of the old `bsd/string.h` failure: radvd includes it unconditionally on non-FreeBSD systems. It now uses `__has_include(<bsd/string.h>)`. musl declares `strlcpy` in `<string.h>`, and configure finds it in libc (`ac_cv_search_strlcpy='none required'`). The build uses `-Werror=implicit-function-declaration`, so a libc without strlcpy would still fail. No libbsd and no fake functions. |
| `radvd.patch`, `radvdump.c` | `AdvTimestamp` printed a `uint64_t` with `%lu`. On 32-bit ARM that prints wrong values. Changed to `PRIu64`. |
| `hg633-ppoll-compat.c` (radvd only) | Linux 2.6.30 fix, see §3. |
| `ip6tables.patch`, `ipt_kernel_headers.h` | The `__GLIBC__ == 2` test sends musl down the "libc5" path (kernel `linux/if.h` and `linux/ip.h` clash with musl). The libc branch is now also taken for `-D__HG633_MUSL__`. |
| `iproute2.patch` | The same `hg633-musl-compat.h` (`__aligned_u64`) as the existing SQM `tc` build. The `ip/` sources are untouched. |

Build flags, also visible in the logs:

- ip6tables: `-D__KERNEL_STRICT_NAMES` (iptables 1.4.6 ships a pre-UAPI `linux/types.h`).
- iproute2: exactly the established `tc` CCOPTS.
- odhcp6c: the upstream CMake warning set including `-Werror` (ubus disabled; ubus is not needed).

## 3. Linux 2.6.30 compatibility audit

These results come from `validation.json` (`linux_2_6_30_arm_syscalls`,
`static_wrapper_audit`, `dynamic_syscall_audit`).

The #50 `arch/arm/kernel/calls.S` table has 363 entries. The following are **missing** on 2.6.30
ARM:

- `pselect6` and `ppoll` (entries 335 and 336 are `sys_ni_syscall`);
- `epoll_pwait`;
- everything from 363 upwards: `accept4`, `recvmmsg`, `sendmmsg`, `prlimit64`, `getrandom`,
  `statx` and the rest.

### radvd: ppoll (real defect, fixed)

The defect:

- radvd's main loop blocks its signals and calls `ppoll(…, &sigempty)`.
- With plain musl on 2.6.30, `ppoll()` returns ENOSYS on every call.
- The loop then spins at 100 % CPU and never reaches the timer path, so no periodic RAs are sent.
- SIGTERM and SIGHUP stay blocked forever.
- radvd's own `#ifndef HAVE_PPOLL` path is also wrong: it never unblocks signals, and a NULL
  timeout becomes a busy `poll(…, 0)`.

The fix (`hg633-ppoll-compat.c`, linked only into radvd/radvdump; its marker string is checked
in the binary):

1. Try the real `SYS_ppoll`.
2. Only on ENOSYS, set the caller's signal mask with `sigprocmask`, call `poll()` and restore the
   mask. `SYS_poll` exists on 2.6.30 ARM.
3. Waits are sliced to at most 1 s. A slice that ends before the caller's timeout returns
   EINTR. radvd treats that as "poll returned early": it re-checks its signal flags and
   recomputes the remaining time from CLOCK_MONOTONIC.

Effect of the fix:

- No RA is sent early.
- Worst-case signal latency is 1 s, in place of the non-atomic mask/poll race.

Measured in the netns lab:

| radvd build | RAs in ~12 s | CPU per 3 s | SIGTERM |
|---|---:|---:|---|
| fix with the fallback forced (simulates 2.6.30) | 4 | 0.00 s | exit in 0.01 s, final RA with router lifetime 0 |
| unpatched radvd, ppoll returning ENOSYS like plain musl on 2.6.30 | 1 (startup only) | 2.98 s (busy loop) | ignored, SIGKILL needed |

### Other system calls

- **Dynamic:** I traced every qemu run with `qemu-arm -strace`. Across all of them, the only call
  made that 2.6.30 does not have is radvd's `ppoll`, which the fix handles.
- **Static:** the libc wrappers linked into the binaries were checked against the list of
  missing calls. Nothing else turned up.
- **musl 1.1.24 behaviour:**
  - `poll` maps to `SYS_poll` and `select` to `SYS__newselect`, both present.
  - `accept4`, `pipe2` and `dup3` have fallbacks.
  - There are no time64 system calls; they arrived in musl 1.2.

### Socket, netlink and sysctl options

All of these were checked in the #50 source and are present:

- `SOCK_CLOEXEC` (2.6.27).
- `IPV6_RECVPKTINFO` (49), `IPV6_RECVHOPLIMIT` (51), `IPV6_TCLASS`, `ICMP6_FILTER`,
  `IPV6_MULTICAST_HOPS`, `SO_BINDTODEVICE`.
- `IPV6_CHECKSUM` at `IPPROTO_RAW` level. In addition, the vendor `raw.c` has `#if 0`'d the RFC
  3542 EINVAL check.
- `SOL_NETLINK`/`NETLINK_ADD_MEMBERSHIP`.
- `NETLINK_NO_ENOBUFS` (new in 2.6.30; radvd only logs if it fails).
- `RTNLGRP_LINK`, `IFLA_OPERSTATE`.
- `/proc/sys/net/ipv6/conf/*/{forwarding,mtu,hop_limit}` and
  `neigh/*/{base_reachable_time_ms,retrans_time_ms}`.

### Known kernel-version gap (no fix needed)

`IFA_F_DADFAILED` (0x08) does not exist in 2.6.30. The odhcp6c check against it can never trigger.
In 2.6.30 an address that fails DAD is deleted by the kernel rather than flagged.

## 4. ip6tables 1.4.6: invocation, extensions, ABI

**Invocation.** Use a single multi-call binary:

- Dispatch is by basename, so install `ip6tables-multi` with the symlinks `ip6tables`,
  `ip6tables-save` and `ip6tables-restore`.
- Alternatively call `ip6tables-multi main|save|restore …`.

Both forms are tested. `ip6tables-restore` supports `--noflush`, `--test` and `--counters`. It
replaces each table in one kernel transaction.

**Extensions linked into the binary** (`--disable-shared`, so there is no `.so` loading):

- `standard`, `tcp`, `udp`, `icmp6`, `state`, `conntrack`, `hl`, `REJECT` (ip6t), `TCPMSS`.

Each was proven with its own help text (`--dport`, `--icmpv6-type`, `--state`, `--ctstate`,
`--hl-eq`, `--reject-with`, `--set-mss`/`--clamp-mss-to-pmtu`). An extension that was not built
fails: `-m limit` gives exit 2, `Couldn't find match 'limit'`.

The build is limited to the matches and targets the #50 kernel can service. These kernel
registrations were read from the source:

- `tcp`/`udp`/`state` (IPv6, rev 0);
- `hl` (IPv6, rev 0);
- `REJECT` (IPv6, rev 0);
- `icmp6`;
- `TCPMSS` (IPv6, rev 0, in the vendor-named `xt_tcpmss_j.ko`);
- `conntrack` rev 0 (IPv4 only) and rev 1 (any family).

**ABI.** Every struct ip6tables passes to the kernel has the same size and offsets when compiled
for ARM from the iptables-1.4.6 headers and from the #50 kernel headers. That covers
`ip6t_entry`/`ip6t_ip6`/`replace`/`getinfo`/`get_entries`, `xt_entry_match`/`target`,
`counters`, and the `icmp6`/`tcp`/`udp`/`state`/`conntrack_mtinfo1`/`hl`/`REJECT`/`tcpmss`
infos (`ip6tables_kernel_abi.identical = true`).

**Parser.**

- 8 invalid rules are rejected with exit 2 and no kernel access.
- 8 valid rules pass the parser and stop at the kernel handle as an unprivileged user (exit 3,
  "you must be root"). They cover:
  - interface and prefix matching;
  - tcp/udp ports;
  - ICMPv6 type;
  - state;
  - conntrack;
  - hop limit 255;
  - REJECT tcp-reset;
  - TCPMSS clamp in mangle;
  - policy;
  - user chain.

**Device requirements and limits:**

- **Run as root, after `insmod`.** Run as root after explicitly loading `nf_conntrack_ipv6`,
  `xt_conntrack`, `xt_hl`, `ip6t_REJECT`, `ip6table_mangle` and `xt_tcpmss_j`.
- **conntrack revision.** Userspace offers conntrack revision 2, which 2.6.30 lacks. As root,
  xtables asks the kernel (`IP6T_SO_GET_REVISION_MATCH`) and falls back to rev 1. That only works
  when the module is already loaded. Unprivileged it prints "Could not determine whether revision
  2 is supported, assuming it is". This is harmless here but never acceptable on the device.
- **Pass `--modprobe`.** Pass `--modprobe=/bin/true` (or a real loader). On a table-init failure
  1.4.6 executes the modprobe program; the tests used `/bin/false` so the host modprobe was never
  run.
- **`--hl-eq` uses `atoi()` (1.4.6 limitation).** `--hl-eq abc` becomes 0. Only numeric literals
  should be generated.
- **Not tested.** Table replace, list, save and restore against the real #50 kernel. That needs
  root on a 2.6.30 kernel.

## 5. ip (iproute2 2.6.29): candidate address/route tool

- **The basename must be exactly `ip`.** `ip.c` treats any longer argv[0] as `ip<object>`;
  `hg633-ip` became object `633-ip` in testing.
  - Install it as a separate path, for example `/usr/lib/hg633-ipv6/ip`, and call it by full path.
  - Do not replace the live `ip`.
- **Verified in the netns lab** (ARM `ip` against the host kernel; the host `ip` confirmed the
  kernel state):
  - `ip -6 addr add … valid_lft 300 preferred_lft 200`; `addr show` reports the remaining
    lifetimes;
  - `addr del`;
  - `route add … via … dev … metric … table 100`;
  - `route replace` (gateway changes in place);
  - a duplicate add returns non-zero with `File exists`;
  - `route add default … metric 1024`;
  - `route del`, both table and default;
  - `link show`.
- **Parser errors:** an invalid prefix gives exit 1; an invalid destination or lifetime gives a
  non-zero exit.
- **Limits of 2.6.29:**
  - no route `expires`;
  - no RA route `pref` keyword;
  - `ip -6 neigh show` could not be judged, because qemu-user's rtnetlink translation refuses
    RTM_GETNEIGH. That is an emulator limit, not an ip result.

## 6. odhcp6c: integration interface

**Invocation.** For example:

`odhcp6c -s <hook> -P 56 -N try -t 120 [-p pidfile] [-d] [-e -l 7] <wan-if>`

- `-P <len>`: request a prefix of that length (0 = any length). `-P <prefix/len>`: hint a
  specific prefix.
- `-N try|force|none`: IA_NA mode.
- `-k`: do not send RELEASE on stop.

**Signals:**

- SIGUSR1: renew now.
- SIGUSR2: release and restart.
- SIGTERM, SIGINT or SIGHUP: exit; sends RELEASE unless `-k`.

odhcp6c configures nothing itself. The hook must add and remove addresses, routes and the
delegated prefix.

**Hook.** The hook is called as `<hook> <ifname> <event>` (exactly 2 arguments).

Events, from source and lab:

- `started`;
- `ra-updated`;
- `bound`;
- `informed` (stateless);
- `updated`;
- `rebound`;
- `unbound`;
- `stopped`.

Lab sequence: `ra-updated, bound, updated, ra-updated, updated, ra-updated, unbound, stopped`.

- Upstream SIGTERMs a hook that is still running when the next event arrives. `started` is
  therefore usually superseded, and hooks can overlap (`unbound` and `stopped` ran together on
  shutdown).
- Hooks must be idempotent, take a lock (`flock`) and always reconcile from the full
  environment, not from deltas.

**Environment.** Lists are space-separated. Lifetimes are the **remaining seconds** at the time
of the event, and `4294967295` means infinite.

| variable | format | lab example |
|---|---|---|
| `ADDRESSES` (IA_NA; only while bound) | `addr/128,preferred,valid,t1,t2` | `2001:db8:1::1000/128,58,118,6,10` |
| `PREFIXES` (IA_PD; only while bound) | `prefix/len,preferred,valid,t1,t2[,class=XXXXXXXX][,excluded=addr/len]` | `2001:db8:ff00::/56,58,118,6,10` |
| `RA_ADDRESSES` (SLAAC, computed by odhcp6c) | `addr/64,preferred,valid,0,0` | `2001:db8:1::ff:fe00:2/64,296,596,0,0` |
| `RA_ROUTES` | `dest/len,gateway,valid,metric`; gateway is empty for on-link | `::/0,fe80::ff:fe00:1,180,512 2001:db8:1::/64,,596,256 2001:db8:99::/48,fe80::ff:fe00:1,400,384` |
| `RA_DNS` / `RA_DOMAINS` | addresses / names | `2001:db8:1::53` / `lab.example` |
| `RDNSS`, `DOMAINS`, `SERVER`, `SNTP_IP`, `NTP_IP`, `NTP_FQDN`, `SIP_*`, `AFTR` | DHCPv6 options | `RDNSS=2001:db8:1::53`, `SERVER=fe80::ff:fe00:1` |
| `RA_HOPLIMIT`, `RA_MTU`, `RA_REACHABLE`, `RA_RETRANSMIT` | integers (0 = not advertised) | `64,0,0,0` |
| `PASSTHRU` | hex of DHCPv6 options requested with `-r` | |

Notes on the `RA_ROUTES` metric:

- It encodes the RA preference: high = 384, medium = 512, low = 640.
- An on-link prefix gets 256.
- Use it as the route metric.

Other notes:

- The upstream `odhcp6c-example-script.sh` parses `PREFIXES` as `addr,preferred,valid[,key=val]`.
  It predates the `t1,t2` fields and is wrong for this revision. Parse 5 positional fields first.
- On `unbound` and `stopped`, `ADDRESSES` and `PREFIXES` are absent but `RA_ROUTES` remains.
  Withdraw the DHCPv6 address and the delegated prefix on those events.
- **PPP:** on a PPP interface `SIOCGIFHWADDR` gives no MAC, so the RA interface ID comes from the
  interface link-local address. That address exists only after the `disable_ipv6` ordering from
  the kernel review (§4 of `../REVIEW.md`).

## 7. radvd: configuration validation

- **What `radvd -c -C <file>` checks:**
  - exit 0 with "syntax ok";
  - exit 1 for a syntax error, an unknown keyword, preferred lifetime > valid lifetime, prefix
    length 129, an invalid address, or a missing file.
- **What it does not check (upstream design):** the interval and MTU checks (`check_iface`, for
  example `MinRtrAdvInterval > 0.75 × MaxRtrAdvInterval`) run only at interface setup. There
  radvd logs "must be at least …", **ignores that interface and keeps running** without sending
  RAs; this was verified in the lab. Lifecycle code should check the log, or keep the intervals
  in a fixed, known-good range.
- **Runtime requirements:**
  - run as root (privsep writes `/proc/sys/net/ipv6/conf/<if>/{mtu,hop_limit}` and the neigh
    timers);
  - set `all.forwarding=1` (otherwise it warns);
  - the LAN interface needs a link-local address, i.e. the `disable_ipv6` ordering.

## 8. Validation summary (`validation.json`)

| check | result |
|---|---|
| ELF static ARM EABI soft-float, no interpreter | 5/5 |
| qemu-arm parser/config tests (valid and invalid inputs, exact exit codes) | 50/50 |
| ip6tables user/kernel struct ABI | identical |
| 2.6.30 system calls needed but missing | only `ppoll` in radvd, fixed and tested |
| netns lab (`unshare -rn`, **host kernel 6.8 under qemu-arm**, not HG633) | 36/38 |

The 2 failing netns checks are explained:

- They are radvd's *real* `ppoll` path under qemu (SIGTERM, and the final RA).
- `qemu_ppoll_probe` shows that qemu-arm 6.2 returns EINTR from `ppoll` but leaves the signal
  pending and blocked in the guest. The native x86_64 run of the same program handles it.
- On 2.6.30 that path is never taken; the fallback path passed.

What the netns lab proves (protocol and format, under emulation):

- radvd sends RAs with a prefix, a route-information option, RDNSS and DNSSL; radvdump decodes
  them.
- odhcp6c with a lab DHCPv6 server:
  - SOLICIT with IA_NA and IA_PD;
  - REQUEST;
  - RENEW at T1 (8 s);
  - RELEASE on stop;
  - correct `ADDRESSES`/`PREFIXES`/`RA_*` formats and remaining lifetimes.
- ip address and route operations change real kernel state.

## 9. Not proven / to test on hardware

None of the following has been shown:

- Any binary running on the HG633 under the #50 kernel. That needs a device boot of #50.
- The ppoll fallback on real 2.6.30. It was only simulated: it is forced in the build and
  exercised on the host.
- ip6tables table replace, save and restore, revision negotiation (conntrack rev 1) and module
  autoload behaviour on #50.
- RA and DHCPv6 sockets on the vendor 2.6.30 stack:
  - `IPV6_CHECKSUM` with the vendor raw.c change;
  - multicast joins on `pppoe-wan` and `br-lan`;
  - SO_BINDTODEVICE on PPP.
- The ISP side:
  - IPv6CP;
  - RA and DHCPv6 on the real WAN (PPPoE or Ethernet);
  - whether IA_NA and/or IA_PD are granted, and the prefix length;
  - renewal and rebind timing;
  - reconnect behaviour.
- LAN side:
  - radvd on `br-lan` with the delegated prefix;
  - client SLAAC and DNS;
  - forwarding and the firewall policy;
  - MTU and MSS behaviour over PPPoE;
  - IPv4 regression.
- Memory and flash footprint on the device. The five files total about 0.76 MB stripped.

## Original delivery layout (private test records)

The following table describes the original local delivery, not this Git directory. Full validation JSON, build logs and lab captures remain private. The repository contains sources and the sanitized review linked in the next section.

| file | content |
|---|---|
| `build-ipv6-userspace-claude.py` | reproducible build (prepare, odhcp6c, radvd, ip6tables, ip, manifest) |
| `test-ipv6-userspace-claude.py`, `netns-lab.py`, `dhcpv6-lab-server.py` | validation; the netns lab and lab DHCPv6 peer are test fixtures only |
| `hg633-ppoll-compat.c`, `patches/` | all local source changes |
| `source-inputs.json`, `toolchain.json` | pins, hashes, toolchain |
| `manifest.json` | private VM binary paths, SHA-256 (stripped and unstripped), sizes, ELF/ABI attributes |
| `validation.json` | all test results and audits |
| `build-logs/` | configure/make logs with full compiler commands |
| `netns-lab/` | lab results, odhcp6c hook events with environment, radvdump captures, ip command transcript, odhcp6c stderr including the qemu syscall trace |


## Reviewed repository layout and independent follow-up

Build/test scripts and the radvd-only compatibility C source are under `tools/ipv6/userspace/`. The source pins, binary hash manifest and patches are under `components/ipv6-userspace/`. Run scripts from their checked-in directory so the compatibility source and netns test peers are found. They still require the documented local source archives/toolchain and use an isolated VM work area; a source-only clone does not contain the native binaries or private inputs.

Codex independently verified all five VM binary sizes/SHA256, static ARM ELF properties and the radvd compatibility marker. A separate non-netns test run passed50/50 parser/config tests and the27-field ip6tables/kernel ABI comparison. The earlier36/38 host-netns result remains reported as such, with two real-ppoll/qemu signal failures and a passing simulated2.6.30 fallback path. It is not relabeled as an all-green HG633 test. Raw lab captures and logs were not imported. Sanitized results: `tests/reports/ipv6-userspace-review.json`.

The production image, package feed, current device and kernel candidate are not changed by importing these reviewed sources. Next integration must serialize/reconcile complete odhcp6c snapshots, validate all prefix/route/lifetime values, preserve IPv4, order firewall and PPP IPv6 enabling, manage LAN RA lifetimes and handle renew/rebind/disconnect. BusyBox flock availability must not be assumed; use a verified lock mechanism. The host namespace test helpers are fixtures and must never be installed as the real ISP/DHCP service.
