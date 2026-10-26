typedef unsigned long usize;typedef unsigned int u32;typedef unsigned char u8;
struct mtd_info_user {u8 type;u32 flags,size,erasesize,writesize,oobsize,ecctype,eccsize;};
static long sys(long n, long a, long b, long c, long d, long e)
{
    register long r0 __asm__("r0")=a, r1 __asm__("r1")=b, r2 __asm__("r2")=c;
    register long r3 __asm__("r3")=d, r4 __asm__("r4")=e, r7 __asm__("r7")=n;
    __asm__ volatile("svc 0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r7) : "memory", "cc");
    return r0;
}
static int same(const char *a, const char *b)
{ while (*a && *a == *b) { a++; b++; } return *a == *b; }
static void say(const char *s)
{
    usize n=0; long done;
    while (s[n]) n++;
    while (n) { done=sys(4,1,(long)s,n,0,0); if(done==-4)continue; if(done<=0)return; s+=done; n-=done; }
}


static int run(long argc,char **argv){long fd,r,before,after;unsigned long long off=0;struct mtd_info_user info;
 if(argc!=2||(!same(argv[1],"--read-only")&&!same(argv[1],"--write-enabled")))return 2;
 fd=sys(5,(long)"/dev/mtd0",same(argv[1],"--read-only")?0:2,0,0,0);if(fd<0)return 1;
 if(sys(54,fd,0x80204d01UL,(long)&info,0,0)||info.size!=0x1ee0000||info.erasesize!=0x20000)return 1;
 before=sys(54,fd,0x40084d0bUL,(long)&off,0,0);if(before!=0)return 1;
 off=same(argv[1],"--read-only")?0:1;
 r=sys(54,fd,0x40084d0cUL,(long)&off,0,0);if(r>=0){say("GUARD_FAILED\n");return 1;}
 off=0;after=sys(54,fd,0x40084d0bUL,(long)&off,0,0);if(after!=before)return 1;
 sys(6,fd,0,0,0,0);say("BADBLOCK_MUTATION_GUARD_PASSED: rejected request; block remains good.\n");return 0;
}
void init_main(long argc,char **argv){int r=run(argc,argv);sys(1,r,0,0,0,0);for(;;){}}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl init_main\nb .\n");
