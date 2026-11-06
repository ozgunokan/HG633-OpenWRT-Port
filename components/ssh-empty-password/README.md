# Empty-root SSH and PTY compatibility

The clean #52 seed originally disabled SSH, and its original Dropbear 0.53.1
rejected an empty password before public-key authentication. The current seed
enables SSH on LAN/recovery and uses the reviewed 0.53.1 build under the separate
`/usr/sbin/hg633-dropbear` name. The original binary remains available.

`blank-password.patch` adds explicit `-B` support. Empty-password `none`
authentication requires that switch, valid account/shell, password authentication
enabled, and root-login permission. It does not bypass `-s`, `-g` or `-w`.
The management model adds `-B` only while the actual root password is empty;
locked, missing and shadow-backed accounts are distinguished. No shared password
or private key is distributed. A header notice links to Administration until a
root password is set.

Build with `python3 components/ssh-empty-password/build.py --cc <ARM-musl-gcc>
--output <new-directory>`. The pinned upstream source and license are retained.
The existing ARM musl 1.1.24 toolchain and autoconf/autoheader are local inputs.
Old configure misdetects musl netdb/openpty declarations: a real ARM executable
must exercise the complete netdb pair and PTY allocation before those definitions
are enabled. Mixing fake getaddrinfo with libc freeaddrinfo caused a startup
crash in an earlier, rejected candidate. Missing openpty caused a rejected PuTTY
terminal request; both failures were corrected before the final artifact.

2026-11-06 evidence: ARM SSH fixtures accepted blank auth only with `-B` and
rejected it without `-B` or with `-s`; seven ARM Lua account fixtures passed.
On the newly installed board, root `none` authentication and forced PTY shell
worked, with stdin resolving to `/dev/pts/0`. The warning rendered in authenticated
LuCI. Native binaries are local inputs listed by hash, not source-Git blobs.
