# DSL WAN ? VDSL/PTM qualification, 2026-10-30

The live VDSL/PTM line now passed PPP authentication/IPCP, public DNS, HTTP and certificate-verified HTTPS. A Windows client connected to HG633 Wi-Fi also passed HTTPS through HG633 DSL NAT. A temporary host route excluded its independent phone Internet for that destination and was removed afterward. The normal WAN configuration was then saved through the authenticated transaction and reconnected automatically after a reboot; LAN DNS and the read-only validation suite passed.

## LuCI setup

Open **Network ? Interfaces ? WAN ? Edit**. Select **DSL / VDSL (PTM)** under **WAN connection**, select PPPoE, enter the ISP username/password, and enter the provider VLAN (35 on the qualified line). Use Save or Save & Apply as usual. The saved password remains masked and the existing reveal button works. Ethernet / LAN1 remains the default for profiles without the new `uplink` field.

Only VDSL/PTM PPPoE is enabled here. ADSL/ATM and PPPoA are not advertised as working. LAN1 remains reserved as the Ethernet uplink; this does not implement the deferred configurable port/VLAN switch matrix. LAN3 management remains unchanged.

## Why IP worked but Internet did not

The PPP control plane reached Linux, but ordinary data did not reach the software PPP path. Matching the VLAN Linux MAC to its configured CFE DMAC alone did not restore traffic. Adding the scoped ingress-0 plus destination-MAC normal CPU delivery rule restored public DNS and verified HTTPS. The rule does not match management, Ethernet or Wi-Fi ingress. The owned flow identifier is retained for reconnects and removed when selecting Ethernet. The normal software firewall/NAT handles LAN clients.

The qualified implementation preserves the CFE VLAN MAC match and adds that CPU rule. It keeps its owned XTM topology for same-VLAN PPP reconnects rather than recreating the still-unqualified DSL root in one boot. Since r45 a new DSL VLAN replaces only the VLAN child while the line stays synchronized; if that fails, the settings are saved and the page asks for a restart (tried on a real VDSL2 line: untagged/36 to 35 reconnected PPPoE in about 6 seconds without a resync). On r44 and older, disable WAN and apply, reboot, then set the new VLAN and enable WAN. A foreign field-test root or changed boot/interface identity is refused.

## Runtime and builds

The runtime is installed in DATA at `/usr/share/hg633-dsl-runtime`; preparation copies the matching vendor libraries/tools into RAM. It uses the existing #49 compatibility module, exact loader/kernel/chip guards and bounded helper. The ordinary boot path does not need the USB field commands. DSL preparation runs in a background boot worker so Wi-Fi/web startup can continue while the line trains.

### RAM folders of the DSL runtime (do not delete)

`prepare.sh` copies the vendor tools into RAM each time the line starts. The folder names are historical: DSL support began as a USB field-test kit, and the names stayed when it became the firmware's DSL runtime. They are **not** test leftovers:

| Folder | Contents | Used by |
|---|---|---|
| `/tmp/hg633-dsl-test/stock` | vendor `tricmd`, `triboot`, `xtmcmd`, their libraries, DSP image | DSL page and status collector, `hg633-dsl-query`, SNR change, DSL WAN start |
| `/tmp/hg633-dsl-field` | `hi_cli`, `read-secret`, `dsl-netprobe`, CA bundle | DSL WAN start (`exec.sh` PATH), LED owner check |

Deleting them does not drop a synced line (the driver is in the kernel), but DSL status, queries and SNR changes fail until the next reboot or until `sh /usr/share/hg633-dsl-runtime/prepare.sh /usr/share/hg633-dsl-runtime` runs again (with the modules loaded and the DSP ready it only copies the tools and reads the version; it does not reload the chip or retrain the line). Since r38 the status collector writes a `README` into both folders that says so. The names are kept on purpose: `prepare.sh` and `exec.sh` are outside the paths the online firmware update may replace, so a rename would only reach fresh installations.

`main/required-local-files.json` pins the matching local vendor/runtime inputs; they are not published in Git. The complete private DATA seed includes the runtime. Application-only and existing firmware-update formats intentionally do **not** carry this new vendor runtime directory: an upgrade from a pre-DSL installation must install the reviewed runtime component first. The guarded WAN code refuses DSL when it is missing. Existing installations where this component is installed can receive the Lua/LuCI changes through the normal application package. Do not describe the source-only repository as a generic fresh-install image.

The old v8 USB PPP test does not gain the CPU rule automatically. Use the normal LuCI DSL WAN path for this qualification; preserve old field records rather than overwriting their sources/manifests in place.

## Validation and remaining limits

See [the sanitized report](../tests/reports/dsl-wan-20261030.json) and [read-only device checks](../tests/dsl/wan-validation.lua). The controlled field comparisons and normal-WAN reboot test are hardware evidence; source hashes/syntax checks alone are not.

Wi-Fi HTTPS and LAN DNS passed. Physical Ethernet-client traffic on this DSL line, a long soak, ADSL/ATM, PPPoA, DSL hardware offload, power-cut recovery and fresh DATA installation remain unqualified. DSL uses the CPU/netfilter path, retaining the SQM/Zapret integration; choose SQM rates for the actual DSL bottleneck instead of blindly reusing the Ethernet 90/45 profile. Raw logs, credentials, client traces and generated personal images remain private.


VDSL/PTM bridge is now available as a separate protocol; see [LAN4 bridge and VLAN output](DSL-BRIDGE.md). Routed PPPoE remains available with its existing account and provider-VLAN settings.
