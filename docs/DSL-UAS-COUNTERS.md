# UAS counter investigation - 2026-10-31

Read-only investigation; no line reset, retrain, PPP reconfiguration, SNR change, counter clear, flash or reboot was performed. Production/UI source is unchanged by this investigation.

## Proven data path

The UI maps `get-dsl-stats` fields `DSTotalUAS` and `USTotalUAS` directly into the UAS row. These are vendor totals; the UI does not calculate them from uptime or count failed Internet requests. The exposed `get-dsl-stats-sht` report has no UAS field, so this interface does not provide a qualified current-ShowTime UAS counterpart.

The original `tricmd` executable prints exactly `DSTotalUAS: %d` and `USTotalUAS: %d`. Offline ARM disassembly shows its `tri_get_dsl_stats` call at 0xc954, the downstream print reading the returned structure at byte offset 88 (0xcac8), and upstream at offset 92 (0xcad8). Their format-string literals at 0xcb60/0xcb64 reference 0xf92f/0xf93f. The matched libtriapi implementation requests parameter 0x11 with a 112-byte payload and handles its byte order internally. This confirms the vendor/CLI field correspondence; it does not validate the DSP's accounting epoch or the correctness of its underlying counters.

Matched tricmd SHA-256: `51118a5cc395cde01ed0e7685ef539f33d556324125a08b22c1a90abc64f5b61`.

## Live observation

Three fresh full snapshots were observed while the ordinary statistics collector was already active. Explicit collector calls correctly declined the existing lock; they did not introduce concurrent driver commands. Snapshot times advanced by approximately 42 seconds. UAS remained 1088 downstream and 212403 upstream. Both STStart and TotalStart advanced by 38 seconds between the first and last line-status reports (individual reports are sampled sequentially). PPP remained CONNECTED, boot identity was unchanged, and SES remained zero in both directions.

The upstream total exceeds the approximately 72700-second router uptime observed at the start. It therefore cannot mean unavailable seconds accumulated solely during this router boot. It also cannot be inferred to be PPP/Internet downtime during the current ShowTime session. This observation alone does not prove a corrupt counter: different retention/reset epochs, far-end accounting and vendor/firmware defects are still alternatives. The exact remote/local origin and reset epoch of this vendor field have not been established and must not be represented as proven.

## Standards context and limitations

UAS denotes unavailable seconds at the DSL line/transceiver performance-monitoring layer, not an Internet ping or PPP outage counter. There are near-/far-end and interval/cumulative variants. [RFC3440](https://datatracker.ietf.org/doc/html/rfc3440#section-4.2.4) describes the UAS objects and [RFC4706 section 2.7.3](https://datatracker.ietf.org/doc/html/rfc4706#section-2.7.3) explains that PM counters need not reset with a transceiver reinitialization. Those ADSL management references explain why reset scope matters; they do not independently qualify this proprietary VDSL/DSP implementation.

No arbitrary division, uptime clamp, zero substitution or subtraction of ShowTime from uptime is justified. Keep the raw total available, identify its scope as unverified, and use observed deltas plus line-state continuity when assessing a current incident. A reset experiment would disrupt the line and was deliberately not performed under the owner's read-only constraint.

## Presentation decision
The owner requested hiding the ambiguous total rather than presenting it as current downtime. The formatted UAS row is omitted and both fields are marked consumed so they do not reappear as generic rows. The original get-dsl-stats raw report retains both totals for diagnostics. This is a presentation change; the proprietary epoch remains unresolved and no DSP counter is reset, changed or clamped.
