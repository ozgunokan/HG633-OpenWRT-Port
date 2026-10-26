/* HAVEGED-only compatibility for the SD56xx ARM syscall table.
 * This kernel explicitly stubs pselect6 but provides the older select syscall.
 * Keep the native implementation where supported. The fallback has a bounded
 * signal-mask race (at most one second); HAVEGED checks its exit flag after
 * every return. It changes no random generation or entropy health tests.
 */
#define _POSIX_C_SOURCE 200809L
#include <sys/select.h>
#include <signal.h>
#include <time.h>
#include <errno.h>
extern int __real_pselect(int,fd_set*,fd_set*,fd_set*,const struct timespec*,const sigset_t*);
int __wrap_pselect(int n,fd_set *r,fd_set *w,fd_set *e,const struct timespec *t,const sigset_t *mask){
 int rc=__real_pselect(n,r,w,e,t,mask);
 if(rc>=0||errno!=ENOSYS)return rc;
 struct timeval tv={1,0};sigset_t old;
 if(t&&t->tv_sec==0){tv.tv_sec=0;tv.tv_usec=t->tv_nsec/1000;}
 if(mask&&sigprocmask(SIG_SETMASK,mask,&old)<0)return -1;
 rc=select(n,r,w,e,&tv);int saved=errno;
 if(mask)sigprocmask(SIG_SETMASK,&old,0);
 errno=saved;return rc;
}
