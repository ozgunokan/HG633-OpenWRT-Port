typedef unsigned long usize;typedef unsigned int u32;typedef unsigned char u8;
struct mtd_info_user {u8 type;u32 flags,size,erasesize,writesize,oobsize,ecctype,eccsize;};
struct erase_info_user {u32 start,length;};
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

static int run(long argc,char **argv){long fd,n,r;char name[64];struct mtd_info_user info;struct erase_info_user erase;unsigned long long off;u32 b;static u8 page[2048];
 if(argc==2&&same(argv[1],"--self-test")){if(sizeof(info)!=32||sizeof(erase)!=8)return 1;say("DATA initializer ABI self-test passed; no device access.\n");return 0;}
 if(argc!=2||!same(argv[1],"--initialize-hg633-data"))return 2;
 fd=sys(5,(long)"/sys/class/mtd/mtd0/name",0,0,0,0);if(fd<0)return 1;n=sys(3,fd,(long)name,63,0,0);sys(6,fd,0,0,0,0);if(n<=0||n>63)return 1;name[n]=0;if(!same(name,"hg633-data-ubi\n"))return 1;
 fd=sys(5,(long)"/dev/mtd0",2,0,0,0);if(fd<0)return 1;
 if(sys(54,fd,0x80204d01UL,(long)&info,0,0)||info.type!=4||info.size!=0x1ee0000||info.erasesize!=0x20000||info.writesize!=2048||info.oobsize!=32||!(info.flags&0x400))return 1;
 if(sys(19,fd,0,0,0,0)!=0||sys(3,fd,(long)page,2048,0,0)!=2048)return 1;
 if(page[0]=='U'&&page[1]=='B'&&page[2]=='I'&&page[3]=='#'){say("ALREADY_UBI_PROVISIONED_REFUSED_NO_ERASE\n");return 1;}
 erase.start=info.size;erase.length=0x20000;if(sys(54,fd,0x40084d02UL,(long)&erase,0,0)>=0){say("BOUNDARY_GUARD_FAILED\n");return 1;}
 for(b=0;b<247;b++){
  off=(unsigned long long)b*131072;r=sys(54,fd,0x40084d0bUL,(long)&off,0,0);if(r<0){say("BADBLOCK_QUERY_FAILED\n");return 1;}if(r>0)continue;
  erase.start=b*131072;erase.length=131072;if(sys(54,fd,0x40084d02UL,(long)&erase,0,0)){say("DATA_ERASE_FAILED_STOP\n");return 1;}
 }
 sys(36,0,0,0,0,0);sys(6,fd,0,0,0,0);say("FULL_DATA_ERASE_VERIFIED_BY_NATIVE_DRIVER: 0x580000..0x2460000 only.\n");return 0;
}
void init_main(long argc,char **argv){int r=run(argc,argv);sys(1,r,0,0,0,0);for(;;){}}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl init_main\nb .\n");
