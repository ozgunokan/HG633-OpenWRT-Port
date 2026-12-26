# SSH server

`/usr/sbin/hg633-dropbear` is Dropbear 2026.95 (since r44; 0.53.1 with a local
patch before), built static for ARM musl. The original Backfire
`/usr/sbin/dropbear` stays on the device but is not started.

Why the update: 0.53.1 only offered `diffie-hellman-group1/14-sha1`, `ssh-rsa`
(SHA-1) and `hmac-sha1`. Current OpenSSH refuses all of them, so a normal
`ssh root@192.168.50.1` failed with "No matching algo kex", then "No matching
algo hostkey". 2026.95 offers curve25519 / ECDH / ML-KEM / sntrup761 /
group14-sha256, `rsa-sha2-256`, and chacha20-poly1305 / AES-CTR with
`hmac-sha2-256`. SHA-1 algorithms are gone: very old clients must be updated.

- The existing host key `/etc/hg633/host_rsa` is kept, so the fingerprint does
  not change.
- `-B` (blank-password login) is an upstream option now; the local patch was
  removed. The management model adds it only while the root password is empty.
  It does not bypass `-s`, `-g` or `-w`.
- `-D /etc/dropbear`: the Administration page stores public keys in
  `/etc/dropbear/authorized_keys`. The old server only read
  `/root/.ssh/authorized_keys`, so keys added on the page had no effect.
  The page accepts Ed25519 and RSA keys. Dropbear refuses the file if it, `/etc/dropbear` or `/etc` is writable by
  group or others.

Build: `python3 components/ssh-empty-password/build.py --cc <ARM-musl-gcc>
--output <new-directory>` (ARM musl 1.1.24 toolchain; `--source` takes an
already downloaded archive, which is hash-checked). Native binaries are local
inputs listed by hash, not source-Git blobs.

2026-12-26 evidence, qemu-arm on the build VM: a 0.53.1 host key loads; OpenSSH
8.9 logs in without any option; Ed25519 and RSA keys; password against an MD5
hash; blank password only with `-B`; refusals for a wrong password, wrong
permissions, `-s`, `-w` and a user without a valid shell; PTY; a 2 MB
transfer. The user-namespace root tests used a build with `initgroups()`
skipped.

Same day on an HG633 (kernel 2.6.30), run from RAM on a second port: OpenSSH
10.6 connected without options (`mlkem768x25519-sha256`, `rsa-sha2-256`);
curve25519 and group14-sha256; blank-password login; PTY; a 300 KB transfer.
Key and password login were not tried on the device.
