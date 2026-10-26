/* Linux ARM EABI, no libc. Kernel 2.6.30 termios/sigaction ABI from owner GPL.
 * Reads a password from the controlling terminal; stdout is a private pipe.
 * Restores ECHO on success, EOF, error, HUP, INT, QUIT, TERM and timeout.
 * SIGKILL/power loss cannot run cleanup; --echo-on provides manual recovery.
 */
typedef unsigned int u32;
struct termios32 {u32 iflag,oflag,cflag,lflag;unsigned char line,cc[19];};
struct old_action {void (*handler)(int);u32 mask,flags;void *restorer;};
static int tty=-1,changed;
static struct termios32 original;
static long call(long nr,long a,long b,long c) {
 register long r7 __asm__("r7")=nr,r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c;
 __asm__ volatile("svc 0":"+r"(r0):"r"(r7),"r"(r1),"r"(r2):"memory","cc");return r0;
}
static void finish(int code) __attribute__((noreturn));
static void finish(int code) {
 if(tty>=0 && changed)call(54,tty,0x5402,(long)&original);
 if(tty>=0)call(6,tty,0,0);
 call(1,code,0,0);for(;;){}
}
static void interrupted(int sig){finish(128+sig);}
static int equal(const char *a,const char *b){while(*a&&*a==*b){a++;b++;}return *a==*b;}
void entry(u32 *stack) {
 int argc=stack[0];char **argv=(char **)(stack+1);struct termios32 hidden;
 struct old_action action;int signals[]={1,2,3,14,15};unsigned int i,n=0;char value[258],c;
 tty=call(5,(long)"/dev/tty",2,0);if(tty<0)finish(69);
 if(call(54,tty,0x5401,(long)&original)<0)finish(69);
 if(argc>1 && equal(argv[1],"--echo-state")) {
  if(original.lflag&8)call(4,1,(long)"ECHO_ON\n",8);else call(4,1,(long)"ECHO_OFF\n",9);finish(0);
 }
 if(argc>1 && equal(argv[1],"--echo-on")) {
  original.lflag|=8;if(call(54,tty,0x5402,(long)&original)<0)finish(69);finish(0);
 }
 action.handler=interrupted;action.mask=0;action.flags=0;action.restorer=0;
 for(i=0;i<5;i++)if(call(67,signals[i],(long)&action,0)<0)finish(69);
 for(i=0;i<sizeof(hidden)/sizeof(u32);i++)((u32 *)&hidden)[i]=((u32 *)&original)[i];
 hidden.lflag&=~(8U|64U);changed=1;
 if(call(54,tty,0x5402,(long)&hidden)<0)finish(69);
 {static const char prompt[]="PPPoE sifresi (gizli; USB kaydedilmez): ";call(4,2,(long)prompt,sizeof(prompt)-1);}
 call(27,120,0,0); /* alarm: never leave a silent terminal indefinitely */
 while(1) {
  long got=call(3,tty,(long)&c,1);if(got!=1)finish(69);
  if(c=='\n'||c=='\r')break;
  if(n>=256 || c==0)finish(64);value[n++]=c;
 }
 call(27,0,0,0);
 if(call(54,tty,0x5402,(long)&original)<0)finish(69);changed=0;
 if(call(4,1,(long)value,n)!=(long)n)finish(69);
 call(4,1,(long)"\n",1);for(i=0;i<n;i++)value[i]=0;finish(0);
}
void _start(void) __attribute__((naked,noreturn));
void _start(void){__asm__ volatile("mov r0, sp\nbl entry\nmov r7, #1\nsvc 0");}
