# Isolated IPv6 integration candidate

Status: source overlay and private #51 firmware candidate assembled; **not installed,
booted or qualified on HG633**. Production remains #49. IPv6 is disabled by default.
This directory is not a claim that a source-only checkout builds a fresh image.
Existing documented vendor, recovery, toolchain and production inputs are required.

## Lifecycle

- `prepare-integration-overlay.py` creates a separate source overlay. It does not
  modify the reviewed production payload. WAN gains Disabled/Automatic IPv6,
  saved through the existing pending-changes transaction. Bridge forces it off;
  bridged IPv6 belongs to the downstream router.
- Routed PPP adds IPv6CP and distinct IPv6 up/down hooks. The current pppd accepted
  these options in plugin-assisted dryrun; no PPP session was started by that test.
- Before pppd creates its interface, the runtime installs an IPv6-only deny policy,
  then enables `all/default.disable_ipv6`. Existing LAN/WAN devices are separately
  enabled. Loopback `::1` is initialized through the owned address journal without
  bouncing the interface. This order addresses the Linux 2.6.30 IPv6CP `EACCES` problem.
- DHCP hooks publish bounded, atomic full snapshots; they never change networking
  or hold a long-running lock. One worker reconciles journaled addresses/routes,
  remaining monotonic lifetimes, PD exclusions, LAN /64 and radvd announcements.
  Prefix loss and renumbering withdraw the old advertisement before address removal.
- INPUT/FORWARD default to DROP, with established traffic, DHCPv6, essential
  ICMPv6, hop-limit-255 ND and delegated-LAN forwarding permitted. There is no NAT6.
  `odhcp6c` supplies userspace RA routes; kernel RA acceptance stays disabled.
- Only journaled resources are removed. Refused EEXIST additions do not become
  owned. SLAAC's implicit connected route is not duplicated. Stop disables IPv6 on
  existing and future devices before restoring the saved filter and sysctls.
- `ip` must see basename `ip`; the package's executable lives at
  `/usr/sbin/hg633-ipv6-ip`, with an owned symlink under the private runtime directory.
  All files fit the **existing** updater path/mode contract; no whitelist was widened.

## Reproduction with the owner's existing VM inputs

On Ubuntu, from `~/hg633/HG633-OpenWRT-Port`:

1. Run `tools/ipv6/build-external-modules.py` against the reviewed #50 tree with a
   new output path. Run `components/pppoe/build_modules_vm.py` similarly. Actual
   retained vendor exports are read; no fake import stubs are generated.
2. `tools/ipv6/complete-private-kernel.py` clones #50 into a new private output,
   substitutes the rebuilt DATA/UBI modules in its own bootstrap, and builds #51.
   #49, #50 and production boot/tag inputs are hash-checked and remain unchanged.
3. Rebuild external and PPP/VLAN modules against that #51 tree. The bootstrap
   DATA/UBI module bytes must equal these final module outputs.
4. `tools/ipv6/package-integrated-kernel.py --report PRIVATE/report.json` uses the
   existing owner-local HiBoot/JFFS2 helpers. It checks sizes, CRCs, protected tag
   fields and byte-identical extracted uImage. Private images are never Git inputs.
5. Generate a new source overlay with `prepare-integration-overlay.py --output NEW`.
   Assemble it and the pinned userspace/modules with `stage-private-candidate.py`.
   Run each tool's `--help` for its required private paths. The existing HG633FW1
   builder supplies bounded paths, source/target identity and rollback metadata.
6. Run `python3 tools/check-source.py`, `python3 tools/ipv6/check-source-pins.py`,
   the Lua tests `tests/ipv6-{plan,lifecycle,runtime,overlay}.lua`, and the two form
   tests (`tests/ipv6-form.js`, `tests/dsl/bridge-form.js`) against the new overlay.

## Evidence and remaining hardware work

See `kernel/candidates/ipv6-51/review.json`. Lua parser/policy/lifecycle, mocked OS
adapter and read-only overlay checks ran using HG633's Lua, not its IPv6 kernel.
The existing #49 firmware validator accepted the **manifest only**. Native parser,
argv0 and radvd configuration tests used qemu on Ubuntu. These are separate from
kernel boot, IPv6CP, ISP RA/IA_PD/IA_NA, LAN SLAAC, DNS, MTU and renewal tests.

The owner currently has **Ethernet only**. No flash or reboot was issued. The
documented first-kernel test uses UART/HiBoot RAM boot. A DATA/userspace rollback
cannot recover an early kernel panic; Ethernet-only bootloader recovery has not
been established. Keep the private candidate out of the public #49 package feed.

Opaque vendor/Wi-Fi modules are retained, not rebuilt from unavailable sources;
matching vermagic, symbol resolution and layout probes do not qualify their runtime.
IPv6 acceleration, IPv6-specific Zapret rules and IPv6 SQM classification also
remain unqualified. Existing IPv4 routing, SNR and package configuration were not
changed. Publish an IPv6 package catalog only after hardware qualification.
