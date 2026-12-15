# tailscaled for HG633

`usr/libexec/hg633-tailscale/tailscaled` is not stored here. It is built from
the upstream source and pinned by hash when the add-on feed is built
(`tools/build-addon-packages.py --binaries <dir>`, file name `tailscaled`).
The same binary is the CLI when started with `TS_BE_CLI=1` (`ts_include_cli`).

The HG633 kernel (Linux 2.6.30, ARMv7 without FPU) needs the same Go fixes as
cloudflared (see CLOUDFLARED-BUILD.md) plus these:

* `GOARM=5` (software floating point) and `go-epoll-wait-arm.patch`.
* `go-accept4-arm.patch`: Go's `syscall.Accept4` (and with it every
  `net.Listener`, including tailscaled's LocalAPI socket) uses `accept4`,
  which ARM gained in 2.6.36 (`accept4: function not implemented`). On ENOSYS
  the patched linux/arm wrapper calls `accept` and sets close-on-exec and
  non-blocking itself (under `ForkLock`, as Go did before `accept4`).
* `tailscale-self-dial.patch` (Tailscale source): with userspace networking,
  connections to the node's own Tailscale address are forwarded to
  127.0.0.1, but the HG633 services (LuCI, SSH) listen only on the LAN and
  recovery addresses. When `TS_HG633_SELF_DIAL` holds an IPv4 address,
  netstack dials that address instead; `hg633-tailscale` sets it to the
  br-lan address and restarts tailscaled when it changes. The connection
  then reaches the router exactly like the shared LAN route to it.
* `recvmmsg` is also missing; Tailscale already skips batched UDP on 2.x kernels.
* There is no TUN driver (no `/dev/net/tun`, add-ons cannot ship kernel
  modules), so tailscaled runs with `--tun=userspace-networking`.

Recipe (Tailscale v1.106.6, Go 1.27.4 as required by its go.mod):

```sh
git clone --depth 1 --branch v1.106.6 https://github.com/tailscale/tailscale
cp -a "$(GOTOOLCHAIN=go1.27.4 go env GOROOT)" goroot && chmod -R u+w goroot
patch -d goroot -p1 < components/addons/go-epoll-wait-arm.patch
patch -d goroot -p1 < components/addons/go-accept4-arm.patch
cd tailscale
patch -p1 < ../components/addons/tailscale-self-dial.patch
TAGS=$(go run ./cmd/featuretags --min --add=cli,netstack,nattraversal,udptransport,portmapper,advertiseroutes,advertiseexitnode,peerapiserver,ipnbus,health,bakedroots,dns)
GOROOT=$PWD/../goroot GOTOOLCHAIN=local PATH=$PWD/../goroot/bin:$PATH \
CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=5 \
go build -trimpath -tags "$TAGS" \
  -ldflags "-s -w -X tailscale.com/version.longStamp=1.106.6-hg633 -X tailscale.com/version.shortStamp=1.106.6" \
  -o tailscaled ./cmd/tailscaled
```

(`featuretags` runs with the host toolchain before the build; its output does
not depend on the patches.) The binary is about 17 MB and runs from flash;
tailscaled uses about 14-16 MB RSS (measured on a small tailnet) (`GOMEMLIMIT=32MiB`, `GOGC=50` in
`hg633-tailscale`). Logging to log.tailscale.com is omitted at build time and
disabled with `TS_NO_LOGS_NO_SUPPORT=true`. Tailscale is BSD-3-Clause; its
source is the upstream tag above.
