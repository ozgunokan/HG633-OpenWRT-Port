/* hg633-ext-erase: erase the storage extension 0x02460000..0x07460000
 * (stock SLAVE bank and the unused area after it) through the "hg633-ext"
 * partition that hg633_data_ubi exposes on request. Every good eraseblock is
 * erased and read back as 0xFF; bad blocks are skipped. The driver refuses
 * writes outside this range. No libc; raw ARM EABI syscalls.
 */
typedef unsigned long usize;typedef unsigned int u32;typedef unsigned char u8;
struct mtd_info_user {u8 type;u32 flags,size,erasesize,writesize,oobsize,ecctype,eccsize;};
struct erase_info_user {u32 start,length;};
static long sys(long n,long a,long b,long c,long d,long e)
{
    register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c;
    register long r3 __asm__("r3")=d,r4 __asm__("r4")=e,r7 __asm__("r7")=n;
    __asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r3),"r"(r4),"r"(r7):"memory","cc");
    return r0;
}
static int same(const char*a,const char*b){while(*a&&*a==*b){a++;b++;}return *a==*b;}
static void say(const char*s){usize n=0;long d;while(s[n])n++;while(n){d=sys(4,1,(long)s,n,0,0);if(d==-4)continue;if(d<=0)return;s+=d;n-=d;}}
static void num(unsigned v){char b[12];int i=11;b[i]=0;do{b[--i]='0'+v%10;v/=10;}while(v);say(b+i);}
static long readfile(const char*p,char*b,unsigned n){long fd=sys(5,(long)p,0,0,0,0),r;if(fd<0)return fd;r=sys(3,fd,(long)b,n-1,0,0);sys(6,fd,0,0,0,0);if(r>=0)b[r]=0;return r;}
static int find_ext(void){
    static char path[]="/sys/class/mtd/mtdXX/name";char name[64];int i;
    for(i=0;i<16;i++){
        if(i<10){path[18]='0'+i;path[19]='/';path[20]='n';path[21]='a';path[22]='m';path[23]='e';path[24]=0;}
        else{path[18]='1';path[19]='0'+i-10;path[20]='/';path[21]='n';path[22]='a';path[23]='m';path[24]='e';}
        if(readfile(path,name,sizeof(name))>0&&same(name,"hg633-ext\n"))return i;
    }
    return -1;
}
static int run(long argc,char**argv){
    struct mtd_info_user info;struct erase_info_user er;static u8 buf[2048];char st[8];
    char dev[]="/dev/mtdXX";long fd,r;int n,k;u32 b,bad=0,done=0;long long off;
    if(argc==2&&same(argv[1],"--self-test")){if(sizeof(info)!=32||sizeof(er)!=8)return 1;say("EXT_ERASE_ABI_SELF_TEST_OK\n");return 0;}
    if(argc!=2||!same(argv[1],"--erase"))return 2;
    if(readfile("/sys/module/hg633_data_ubi/parameters/ext_state",st,sizeof(st))<=0||st[0]!='0'){say("EXTENSION_ALREADY_IN_DATA\n");return 1;}
    n=find_ext();if(n<0){say("HG633_EXT_NOT_EXPOSED\n");return 1;}
    if(n<10){dev[8]='0'+n;dev[9]=0;}else{dev[8]='1';dev[9]='0'+n-10;}
    fd=sys(5,(long)dev,2,0,0,0);if(fd<0){say("HG633_EXT_OPEN_FAILED\n");return 1;}
    if(sys(54,fd,0x80204d01UL,(long)&info,0,0)||info.type!=4||info.size!=0x05000000||info.erasesize!=0x20000||info.writesize!=2048||!(info.flags&0x400)){say("HG633_EXT_GEOMETRY_REFUSED\n");return 1;}
    for(b=0;b<640;b++){
        off=(long long)b*0x20000;r=sys(54,fd,0x40084d0bUL,(long)&off,0,0);
        if(r<0){say("BADBLOCK_QUERY_FAILED\n");return 1;}
        if(r>0){bad++;continue;}
        er.start=b*0x20000;er.length=0x20000;
        if(sys(54,fd,0x40084d02UL,(long)&er,0,0)){say("ERASE_FAILED_AT_BLOCK ");num(b);say("\n");return 1;}
        if(sys(19,fd,(long)er.start,0,0,0)!=(long)er.start){say("SEEK_FAILED\n");return 1;}
        for(k=0;k<64;k++){
            r=sys(3,fd,(long)buf,2048,0,0);
            if(r!=2048){say("READBACK_FAILED_AT_BLOCK ");num(b);say("\n");return 1;}
            for(r=0;r<2048;r++)if(buf[r]!=0xff){say("NOT_ERASED_AT_BLOCK ");num(b);say("\n");return 1;}
        }
        done++;
        if((b&63)==63){say("ERASED ");num(b+1);say("/640\n");}
    }
    sys(36,0,0,0,0,0);sys(6,fd,0,0,0,0);
    say("EXTENSION_ERASED_AND_VERIFIED good=");num(done);say(" bad=");num(bad);say("\n");
    return done>=600?0:1;
}
void init_main(long argc,char**argv){int r=run(argc,argv);sys(1,r,0,0,0,0);for(;;){}}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl init_main\nb .\n");
