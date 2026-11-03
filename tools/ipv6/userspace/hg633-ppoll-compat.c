/*
 * HG633 Linux 2.6.30 ARM compatibility for ppoll(2), linked only into radvd.
 *
 * Linux 2.6.30 on ARM has no ppoll/pselect6 system calls: arch/arm/kernel/calls.S
 * entries 335/336 are sys_ni_syscall ("eventually pselect6/ppoll"), so musl's
 * ppoll() returns -1/ENOSYS there. radvd 2.20 blocks its signals and only unblocks
 * them inside ppoll(); with ENOSYS its main loop spins at 100% CPU, never reaches the
 * timer path (no RAs are sent) and never sees SIGTERM/SIGHUP.
 *
 * This file overrides libc's ppoll() at static link time:
 *   1. try the real system call (newer kernels and host tests use it unchanged);
 *   2. only on ENOSYS: install the caller's signal mask with sigprocmask(), poll()
 *      (SYS_poll exists on 2.6.30 ARM) and restore the original mask.
 * The emulation is not atomic: a signal that arrives between sigprocmask() and
 * poll() is handled immediately but does not interrupt poll(). To bound that latency,
 * a long wait is split into slices of at most HG633_PPOLL_SLICE_MS; when a slice ends
 * before the caller's timeout, -1/EINTR is returned. radvd treats that as "poll
 * returned early": it re-checks its signal flags and recomputes the remaining time
 * from CLOCK_MONOTONIC, so no early RA timer fires. Return value 0 is only reported
 * once the full timeout has elapsed.
 *
 * Test-only builds: -DHG633_PPOLL_FORCE_FALLBACK skips step 1 (simulates 2.6.30 on a
 * newer host); -DHG633_PPOLL_SIMULATE_ENOSYS makes ppoll() fail like plain musl on
 * 2.6.30 (used to demonstrate the original failure). Neither is used for out/radvd.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

/* marker so the manifest/audit can prove this object is linked */
__attribute__((used)) static const char hg633_ppoll_compat_id[] = "hg633-ppoll-compat-1";

#ifndef HG633_PPOLL_SLICE_MS
#define HG633_PPOLL_SLICE_MS 1000
#endif

int ppoll(struct pollfd *fds, nfds_t n, const struct timespec *to, const sigset_t *mask)
{
#ifdef HG633_PPOLL_SIMULATE_ENOSYS
	(void)fds; (void)n; (void)to; (void)mask;
	errno = ENOSYS;
	return -1;
#else
	int ms, slice, r, saved;
	sigset_t orig;

#if defined(SYS_ppoll) && !defined(HG633_PPOLL_FORCE_FALLBACK)
	{
		struct timespec tmp, *tp = 0;
		long k;

		if (to) {
			tmp = *to;
			tp = &tmp;
		}
		k = syscall(SYS_ppoll, fds, n, tp, mask, _NSIG / 8);
		if (k >= 0 || errno != ENOSYS)
			return (int)k;
	}
#endif
	if (!to) {
		ms = -1;
	} else if (to->tv_sec < 0 || to->tv_nsec < 0 || to->tv_nsec >= 1000000000L) {
		errno = EINVAL;
		return -1;
	} else if (to->tv_sec >= INT_MAX / 1000 - 1) {
		ms = INT_MAX;
	} else {
		ms = (int)(to->tv_sec * 1000 + (to->tv_nsec + 999999L) / 1000000L);
	}
	slice = (ms < 0 || ms > HG633_PPOLL_SLICE_MS) ? HG633_PPOLL_SLICE_MS : ms;

	if (mask && sigprocmask(SIG_SETMASK, mask, &orig) < 0)
		return -1;
	r = poll(fds, n, slice);
	saved = errno;
	if (mask)
		sigprocmask(SIG_SETMASK, &orig, 0);
	if (r == 0 && slice != ms) {
		errno = EINTR;
		return -1;
	}
	errno = saved;
	return r;
#endif
}
