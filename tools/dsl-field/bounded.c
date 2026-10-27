/* HG633 bounded command launcher. No libc. Linux ARM EABI (the shipped
 * payload/bounded, kernel 2.6.30) and x86_64 (desktop tests only).
 *
 * usage: bounded <seconds> <outfile> <command> [args...]
 *
 * - The command runs as `/bin/sh -c 'exec "$0" "$@"' command args...` in the
 *   CALLER'S working directory and environment, in a NEW SESSION (setsid),
 *   so its process group id equals its PID.
 * - stdout+stderr go to <outfile> (created O_EXCL, 0600), stdin is
 *   /dev/null and every other inherited descriptor is closed. No descendant
 *   can therefore hold the caller's output pipe open: EOF for the caller
 *   depends only on this launcher, which itself always ends at the deadline.
 * - The main child is detected with waitid(WNOWAIT) and kept as a zombie
 *   until the very end, so its PID/PGID cannot be re-used while we may still
 *   signal the group. No PID scanning is used for signalling, no killall.
 * - Whole process group (main command and every descendant that did not
 *   create its own session, including ones that changed cwd or were
 *   re-parented) is bounded by the deadline:
 *     main still running at deadline        -> FIELD_COMMAND_TIMEOUT stage=main
 *     main exited, group members remain     -> wait; at deadline
 *                                              FIELD_COMMAND_BACKGROUND_STOPPED
 *     SIGINT/SIGTERM/SIGHUP to the launcher -> FIELD_COMMAND_INTERRUPTED
 *   Programs that create their own session (proper daemons) leave the group
 *   and are neither waited for nor signalled; long-lived services must be
 *   started outside this launcher.
 * - Nesting: the outermost launcher creates <outfile>.reg and exports
 *   HG633_BOUNDED_REG. Inner launchers register "+pgid" there and write
 *   "-pgid" before releasing their zombie. On timeout the outermost launcher
 *   freezes its own group (which contains the inner launchers, so their
 *   zombies stay pinned), kills every still-registered inner group, then its
 *   own group. An inner launcher bounds only its own group.
 * - Exit status: main command status (128+signal if killed); 64 usage;
 *   70 setup failure; 127 exec failure (reported by the shell).
 * - Reports go to stderr (exec.sh stores them separately).
 */
typedef unsigned long ul;
#if defined(__arm__)
#define NR_exit 1
#define NR_fork 2
#define NR_read 3
#define NR_write 4
#define NR_open 5
#define NR_close 6
#define NR_execve 11
#define NR_kill 37
#define NR_dup2 63
#define NR_setsid 66
#define NR_nanosleep 162
#define NR_rt_sigprocmask 175
#define NR_rt_sigpending 176
#define NR_getdents64 217
#define NR_clock_gettime 263
#define NR_waitid 280
#define NR_wait4 114
#define SI_PID 3
#define SI_STATUS 5
static long sys6(long n,long a,long b,long c,long d,long e) {
 register long r7 __asm__("r7")=n,r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c,r3 __asm__("r3")=d,r4 __asm__("r4")=e;
 __asm__ volatile("svc 0":"+r"(r0):"r"(r7),"r"(r1),"r"(r2),"r"(r3),"r"(r4):"memory","cc");return r0;
}
void _start(void) __attribute__((naked,noreturn));
void _start(void){__asm__ volatile("mov r0, sp\nbl entry\nmov r7, #1\nsvc 0");}
#elif defined(__x86_64__)
#define NR_exit 60
#define NR_fork 57
#define NR_read 0
#define NR_write 1
#define NR_open 2
#define NR_close 3
#define NR_execve 59
#define NR_kill 62
#define NR_dup2 33
#define NR_setsid 112
#define NR_nanosleep 35
#define NR_rt_sigprocmask 14
#define NR_rt_sigpending 127
#define NR_getdents64 217
#define NR_clock_gettime 228
#define NR_waitid 247
#define NR_wait4 61
#define SI_PID 4
#define SI_STATUS 6
static long sys6(long n,long a,long b,long c,long d,long e) {
 register long r10 __asm__("r10")=d,r8 __asm__("r8")=e;long r;
 __asm__ volatile("syscall":"=a"(r):"a"(n),"D"(a),"S"(b),"d"(c),"r"(r10),"r"(r8):"rcx","r11","memory","cc");return r;
}
void _start(void) __attribute__((naked,noreturn));
void _start(void){__asm__ volatile("mov %rsp, %rdi\nand $-16, %rsp\ncall entry\nmov $60, %eax\nsyscall");}
#else
#error unsupported architecture
#endif
/* Kernel ABI sizes (v8). rt_sig* take an 8-byte kernel sigset on ARM32 and
 * x86_64 alike; siginfo is 128 bytes. Never use `unsigned long` for these:
 * it is only 4 bytes on ARM32 (v7 bug: rt_sigpending overwrote 4 bytes). */
#define KSIGSET_BYTES 8
#define SIGINFO_BYTES 128
typedef unsigned int ksigset[KSIGSET_BYTES/sizeof(unsigned int)];
_Static_assert(sizeof(ksigset)==KSIGSET_BYTES,"kernel sigset must be 8 bytes");
#define sys3(n,a,b,c) sys6(n,(long)(a),(long)(b),(long)(c),0,0)
#define SIGHUP 1
#define SIGINT 2
#define SIGKILL 9
#define SIGTERM 15
#define SIGCONT 18
#define SIGSTOP 19

static void out(int fd,const char *s){long n=0;while(s[n])n++;sys3(NR_write,fd,s,n);}
static void outn(int fd,long v){char b[24];int i=23;b[i]=0;if(v<0){out(fd,"-");v=-v;}do{b[--i]='0'+v%10;v/=10;}while(v);out(fd,b+i);}
static void quit(int code) __attribute__((noreturn));
static void quit(int code){sys3(NR_exit,code,0,0);for(;;){}}
static long num(const char *s){long v=0;if(!*s)return -1;while(*s){if(*s<'0'||*s>'9')return -1;v=v*10+(*s++-'0');if(v>100000000)return -1;}return v;}
static int starts(const char *s,const char *p){while(*p)if(*s++!=*p++)return 0;return 1;}
static long now_ms(void){long ts[2];if(sys3(NR_clock_gettime,1,ts,0)<0)quit(70);return ts[0]*1000+ts[1]/1000000;}
static void nap(long ms){long ts[2]={ms/1000,(ms%1000)*1000000};sys3(NR_nanosleep,ts,0,0);}

static long child,limit_s;
static char regpath[512];
static int nested;

/* Live (non-zombie) members of process group pg, from /proc/<pid>/stat. */
static int members(long pg) {
 static char dirbuf[4096];char path[40],st[512];int count=0;
 int d=sys3(NR_open,"/proc",0,0);if(d<0)return 1; /* unknown: assume present */
 for(;;) {
  long n=sys3(NR_getdents64,d,dirbuf,sizeof dirbuf);if(n<=0)break;
  for(long off=0;off<n;) {
   unsigned short reclen=*(unsigned short *)(dirbuf+off+16);char *name=dirbuf+off+19;off+=reclen;
   long pid=num(name);if(pid<=0)continue;
   int i=0;const char *p="/proc/";while(*p)path[i++]=*p++;p=name;while(*p&&i<30)path[i++]=*p++;p="/stat";while(*p)path[i++]=*p++;path[i]=0;
   int f=sys3(NR_open,path,0,0);if(f<0)continue;long got=sys3(NR_read,f,st,sizeof st-1);sys3(NR_close,f,0,0);if(got<=0)continue;st[got]=0;
   long close_paren=-1;for(long k=0;k<got;k++)if(st[k]==')')close_paren=k;if(close_paren<0||close_paren+2>=got)continue;
   char state=st[close_paren+2];char *q=st+close_paren+3;
   /* fields after state: ppid pgrp */
   while(*q==' ')q++;while(*q&&*q!=' ')q++;while(*q==' ')q++;
   long g=0;while(*q>='0'&&*q<='9')g=g*10+(*q++-'0');
   if(g==pg&&state!='Z'&&state!='X')count++;
  }
 }
 sys3(NR_close,d,0,0);return count;
}
static void kill_registered(void) {
 static char buf[16384];long plus[512];int np=0;
 if(nested||!regpath[0])return;
 int f=sys3(NR_open,regpath,0,0);if(f<0)return;long n=sys3(NR_read,f,buf,sizeof buf-1);sys3(NR_close,f,0,0);if(n<=0)return;buf[n]=0;
 for(char *p=buf;*p;) {
  char sign=*p++;long v=0;while(*p>='0'&&*p<='9')v=v*10+(*p++-'0');while(*p&&*p!='\n')p++;if(*p)p++;
  if(v<=1)continue;
  if(sign=='+'&&np<512)plus[np++]=v;
  else if(sign=='-')for(int i=0;i<np;i++)if(plus[i]==v)plus[i]=0;
 }
 for(int i=0;i<np;i++)if(plus[i]>1){sys3(NR_kill,-plus[i],SIGKILL,0);out(2,"FIELD_COMMAND_NESTED_GROUP_STOPPED pgid=");outn(2,plus[i]);out(2,"\n");}
}
static void stop_group(void) {
 /* Our zombie/live child pins pgid=child; nothing else can own that id. */
 sys3(NR_kill,-child,SIGSTOP,0);
 kill_registered();
 sys3(NR_kill,-child,SIGKILL,0);sys3(NR_kill,child,SIGKILL,0);
 sys3(NR_kill,-child,SIGCONT,0);
 for(int i=0;i<40&&members(child)>0;i++)nap(50);
}
static void reg_write(char sign,long v) {
 if(!nested)return;
 int f=sys3(NR_open,regpath,1|1024,0);if(f<0)return; /* O_WRONLY|O_APPEND */
 char b[24];int i=23;b[i--]='\n';do{b[i--]='0'+v%10;v/=10;}while(v);b[i]=sign;sys3(NR_write,f,b+i,24-i);sys3(NR_close,f,0,0);
}
/* --abi-probe: exercise the exact raw calls with guard words around each
 * buffer, in this binary, on the real kernel. Touches only itself and one
 * short-lived child. Exit 0 and ABI_PROBE_OK when every guard survives. */
static int abi_probe(void) {
 const unsigned int G=0x12345678U;int bad=0;
 struct {unsigned int g0;ksigset set;unsigned int g1;} old={G,{0,0},G},pend={G,{0,0},G};
 struct {unsigned int g0;long info[SIGINFO_BYTES/sizeof(long)];unsigned int g1;} w;
 if(sys6(NR_rt_sigprocmask,0,0,(long)old.set,KSIGSET_BYTES,0)!=0){out(2,"ABI_PROBE_FAIL rt_sigprocmask\n");bad=1;}
 if(sys6(NR_rt_sigpending,(long)pend.set,KSIGSET_BYTES,0,0,0)!=0){out(2,"ABI_PROBE_FAIL rt_sigpending\n");bad=1;}
 if(old.g0!=G||old.g1!=G||pend.g0!=G||pend.g1!=G){out(2,"ABI_PROBE_FAIL sigset guard overwritten\n");bad=1;}
 long pid=sys3(NR_fork,0,0,0);
 if(pid==0)quit(7);
 if(pid<0){out(2,"ABI_PROBE_FAIL fork\n");return 1;}
 w.g0=G;w.g1=G;for(unsigned int i=0;i<sizeof w.info/sizeof w.info[0];i++)w.info[i]=0;
 int *si=(int *)w.info;long r=-1;
 for(int i=0;i<100;i++){r=sys6(NR_waitid,1,pid,(long)w.info,4|0x01000000,0);if(r==0)break;nap(10);}
 if(r!=0||si[SI_PID]!=pid||si[2]!=1||si[SI_STATUS]!=7){out(2,"ABI_PROBE_FAIL waitid fields\n");bad=1;}
 if(w.g0!=G||w.g1!=G){out(2,"ABI_PROBE_FAIL siginfo guard overwritten\n");bad=1;}
 int ws=0;sys6(NR_wait4,pid,(long)&ws,0,0,0);
 if(((ws>>8)&0xff)!=7){out(2,"ABI_PROBE_FAIL wait4 status\n");bad=1;}
 if(bad)return 1;
 out(1,"ABI_PROBE_OK sigset_bytes=");outn(1,KSIGSET_BYTES);out(1," siginfo_bytes=");outn(1,SIGINFO_BYTES);out(1," guards_intact waitid_nowait+wait4_status=7\n");
 return 0;
}
void entry(long *stack) {
 long argc=stack[0];char **argv=(char **)(stack+1);char **envp=argv+argc+1;
 static char *newenv[512];static char regenv[600];static char *shargv[260];
 if(argc==2&&starts(argv[1],"--abi-probe")&&argv[1][11]==0)quit(abi_probe());
 if(argc<4){out(2,"usage: bounded <seconds> <outfile> <command> [args...]\n");quit(64);}
 limit_s=num(argv[1]);if(limit_s<1||limit_s>3600)quit(64);
 if(argc-3>250)quit(64);
 /* Registry: inherit from an outer launcher, or create our own. */
 int e=0;const char *inherited=0;
 for(char **p=envp;*p;p++){if(starts(*p,"HG633_BOUNDED_REG="))inherited=*p+18;else if(e<500)newenv[e++]=*p;}
 if(inherited&&inherited[0]){
  nested=1;int i=0;while(inherited[i]&&i<510){regpath[i]=inherited[i];i++;}regpath[i]=0;
 } else {
  int i=0;const char *s=argv[2];while(s[i]&&i<500){regpath[i]=s[i];i++;}const char *x=".reg";while(*x)regpath[i++]=*x++;regpath[i]=0;
  int f=sys3(NR_open,regpath,1|64|128,0600);if(f<0){out(2,"FIELD_COMMAND_SETUP_FAILED registry\n");quit(70);}sys3(NR_close,f,0,0);
 }
 {int i=0;const char *x="HG633_BOUNDED_REG=";while(*x)regenv[i++]=*x++;const char *s=regpath;while(*s)regenv[i++]=*s++;regenv[i]=0;newenv[e++]=regenv;newenv[e]=0;}
 shargv[0]="sh";shargv[1]="-c";shargv[2]="exec \"$0\" \"$@\"";
 for(long i=3;i<argc;i++)shargv[i]=argv[i];shargv[argc]=0;
 /* Block INT/TERM/HUP here; they are polled, never lost. */
 /* Linux raw rt_sig* ABI consumes an 8-byte kernel sigset on ARM32
  * too. A single unsigned long is only 4 bytes there. */
 ksigset block={(1U<<(SIGHUP-1))|(1U<<(SIGINT-1))|(1U<<(SIGTERM-1)),0};
 ksigset empty={0,0},pending={0,0};
 _Static_assert(sizeof block==KSIGSET_BYTES&&sizeof pending==KSIGSET_BYTES,"sigset size");
 sys6(NR_rt_sigprocmask,0,(long)block,0,KSIGSET_BYTES,0);
 int o=sys3(NR_open,argv[2],1|64|128,0600);if(o<0){out(2,"FIELD_COMMAND_SETUP_FAILED output\n");quit(70);}
 long start=now_ms(),deadline=start+limit_s*1000;
 child=sys3(NR_fork,0,0,0);
 if(child<0){out(2,"FIELD_COMMAND_SETUP_FAILED fork\n");quit(70);}
 if(child==0){
  sys6(NR_rt_sigprocmask,2,(long)empty,0,KSIGSET_BYTES,0); /* SIG_SETMASK: restore */
  sys3(NR_setsid,0,0,0);
  int z=sys3(NR_open,"/dev/null",0,0);if(z>=0){sys3(NR_dup2,z,0,0);}
  sys3(NR_dup2,o,1,0);sys3(NR_dup2,o,2,0);
  for(int fd=3;fd<1024;fd++)sys3(NR_close,fd,0,0);
  sys3(NR_execve,"/bin/sh",shargv,newenv);
  quit(127);
 }
 sys3(NR_close,o,0,0);
 reg_write('+',child);
 int exited=0,status_code=0,stage=0;long info[SIGINFO_BYTES/sizeof(long)];
 for(;;) {
  if(!exited){
   for(unsigned int i=0;i<sizeof info/sizeof info[0];i++)info[i]=0;
   int *si=(int *)info;
   /* P_PID=1, WEXITED=4, WNOHANG=1, WNOWAIT=0x01000000 */
   if(sys6(NR_waitid,1,child,(long)info,4|1|0x01000000,0)==0&&si[SI_PID]==child){
    exited=1;int code=si[2],st=si[SI_STATUS];status_code=code==1?st:128+st;
   }
  }
  if(exited&&members(child)==0)break;
  sys6(NR_rt_sigpending,(long)pending,KSIGSET_BYTES,0,0,0);
  if(pending[0]&block[0]){stage=3;break;}
  if(now_ms()>=deadline){stage=exited?2:1;break;}
  nap(exited?100:50);
 }
 if(stage){
  stop_group();
  if(stage==1){out(2,"FIELD_COMMAND_TIMEOUT stage=main limit=");outn(2,limit_s);out(2,"\n");}
  else if(stage==2){out(2,"FIELD_COMMAND_BACKGROUND_STOPPED limit=");outn(2,limit_s);out(2," main_exit=");outn(2,status_code);out(2,"\n");}
  else out(2,"FIELD_COMMAND_INTERRUPTED\n");
 }
 reg_write('-',child);
 int ws=0;sys6(NR_wait4,child,(long)&ws,0,0,0);
 if(stage==1||stage==3){int sig=ws&0x7f;status_code=sig?128+sig:((ws>>8)&0xff);}
 quit(status_code);
}
