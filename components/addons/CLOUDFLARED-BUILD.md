# cloudflared for HG633

`usr/libexec/hg633-cloudflared/cloudflared` is not stored here. It is built
from the upstream source and pinned by hash when the add-on feed is built
(`tools/build-addon-packages.py --binaries <dir>`, file name `cloudflared`).

The HG633 runs Linux 2.6.30 on an ARMv7 CPU without a floating-point unit
(`Features: swp half thumb fastmult edsp`), so the stock release binaries do
not start:

* `GOARM=7` builds stop with *Illegal instruction* (VFP). Build with `GOARM=5`
  (software floating point).
* Go 1.24+ uses `epoll_pwait` (ARM syscall 346), which this kernel does not
  provide (`epollwait ... failed with 38`). `go-epoll-wait-arm.patch` makes
  the Go runtime call `epoll_wait` (252) on linux/arm; the arguments are the
  same apart from the unused signal mask.
* QUIC needs `recvmmsg`, missing on this kernel. The add-on always runs with
  `--protocol http2`.

Recipe (cloudflared 2026.11.2, Go 1.27.4 as required by its go.mod):

```sh
git clone --depth 1 --branch 2026.11.2 https://github.com/cloudflare/cloudflared
cp -a "$(GOTOOLCHAIN=go1.27.4 go env GOROOT)" goroot && chmod -R u+w goroot
patch -d goroot -p1 < components/addons/go-epoll-wait-arm.patch
cd cloudflared
GOROOT=$PWD/../goroot GOTOOLCHAIN=local PATH=$PWD/../goroot/bin:$PATH \
CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=5 \
go build -a -mod=mod -trimpath \
  -ldflags "-s -w -X main.Version=2026.11.2 -X main.BuildTime=2026-11-28" \
  -o cloudflared ./cmd/cloudflared
```

The binary runs from flash (about 25 MB, file pages are loaded on demand) and
uses about 20 MB RAM with four HTTP/2 connections. cloudflared is Apache-2.0;
its source is the upstream tag above.
