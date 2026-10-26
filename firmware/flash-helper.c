/* HG633 MAIN-only MTD copier. No libc, no arbitrary offsets/partition names.
 * The shared DATA NAND driver enforces a second, independent write boundary.
 */
typedef unsigned int u32;
typedef unsigned char u8;
typedef unsigned long long u64;
void *memset(void *ptr,int value,unsigned int length){u8*p=ptr;while(length--)*p++=(u8)value;return ptr;}
static int decimal(int index,char*p){int tens=0;while(index>=10){index-=10;tens++;}if(tens){p[0]='0'+tens;p[1]='0'+index;return 2;}p[0]='0'+index;return 1;}
struct info {u8 type;u32 flags,size,erase,page,oob,ecctype,eccsize;};
struct erase {u32 start,length;};
typedef char info_size[sizeof(struct info)==32?1:-1];
static u8 buffer[2048],verify[2048],taghead[512];
static long sc(long n,long a,long b,long c)
{register long r0 __asm__("r0")=a,r1 __asm__("r1")=b,r2 __asm__("r2")=c,r7 __asm__("r7")=n;__asm__ volatile("svc 0":"+r"(r0):"r"(r1),"r"(r2),"r"(r7):"memory","cc");return r0;}
static int eq(const char*a,const char*b){while(*a&&*a==*b){a++;b++;}return *a==*b;}
static void say(const char*s){u32 n=0;long k;while(s[n])n++;while(n){k=sc(4,1,(long)s,n);if(k==-4)continue;if(k<=0)return;s+=k;n-=k;}}
static int error(const char*s){say(s);say("\nSTOP: no further operations.\n");return 1;}
static int transfer(long fd,u8*p,u32 n,int write){long k;while(n){k=sc(write?4:3,fd,(long)p,n);if(k==-4)continue;if(k<=0)return 0;n-=k;p+=k;}return 1;}
static int seek(long fd,u32 pos){return sc(19,fd,pos,0)==(long)pos;}
static u32 le(const u8*p){return p[0]|((u32)p[1]<<8)|((u32)p[2]<<16)|((u32)p[3]<<24);}
static u32 crc(u32 c,const u8*p,u32 n){u32 i;while(n--){c^=*p++;for(i=0;i<8;i++)c=(c>>1)^((0-(c&1))&0xedb88320);}return c;}
static int regular_size(long fd,u32 n){return sc(19,fd,0,2)==(long)n&&seek(fd,0);}
static int imagecheck(const char*boot,const char*tag,const char*old)
{
 long b=sc(5,(long)boot,0,0),t=sc(5,(long)tag,0,0),o=-1;u32 c=~0U,i,off;
 if(b<0||t<0||!regular_size(b,0x400000)||!regular_size(t,0x20000))return error("IMAGE_SIZE_OR_OPEN_FAILED");
 if(!transfer(t,taghead,512,0)||crc(~0U,taghead,508)!=le(taghead+508)||le(taghead+0x3c)!=0x400000)return error("TAG_CRC_OR_BOOT_LENGTH_FAILED");
 for(off=0;off<0x400000;off+=2048){if(!transfer(b,buffer,2048,0))return error("IMAGE_READ_FAILED");c=crc(c,buffer,2048);}
 if(c!=le(taghead+0x1f4))return error("BOOT_VENDOR_CRC_FAILED");
 if(old){
  o=sc(5,(long)old,0,0);if(o<0||!regular_size(o,0x20000)||!seek(t,0))return error("ORIGINAL_TAG_OPEN_FAILED");
  for(off=0;off<0x20000;off+=2048){
   if(!transfer(t,buffer,2048,0)||!transfer(o,verify,2048,0))return error("TAG_COMPARE_READ_FAILED");
   for(i=0;i<2048;i++){u32 at=off+i;if((at>=0x3c&&at<0x40)||(at>=0x1f4&&at<0x1f8)||(at>=0x1fc&&at<0x200))continue;if(buffer[i]!=verify[i])return error("PROTECTED_TAG_METADATA_CHANGED");}
  }
  sc(6,o,0,0);
 }
 sc(6,b,0,0);sc(6,t,0,0);say("MAIN_IMAGE_CRCS_AND_METADATA_CHECKED\n");return 0;
}
static int finddevice(const char*component,u32*size)
{
 int i;char path[32]="/sys/class/mtd/mtd",name[64];const char*want;
 if(eq(component,"boot")){want="hg633-main-boot";*size=0x400000;}else if(eq(component,"tag")){want="hg633-main-tag";*size=0x20000;}else return -1;
 for(i=0;i<32;i++){
  long f,n;int pos=18;const char*suffix="/name";
  pos+=decimal(i,path+pos);
  while(*suffix)path[pos++]=*suffix++;
  path[pos]=0;
  f=sc(5,(long)path,0,0);if(f<0)continue;n=sc(3,f,(long)name,63);sc(6,f,0,0);if(n<=0)continue;
  if(name[n-1]=='\n'){n--;}
  name[n]=0;if(eq(name,want))return i;
 }
 return -1;
}
static int partition(const char*component,int writing)
{
 u32 size;int index=finddevice(component,&size);char path[20]="/dev/mtd";long fd;struct info info;
 if(index<0)return -1;
 path[8+decimal(index,path+8)]=0;
 sc(14,(long)path,0020000|0600,(90<<8)|(index*2));
 fd=sc(5,(long)path,writing?2:0,0);if(fd<0)return -1;
 if(sc(54,fd,0x80204d01,(long)&info)||info.type!=4||info.size!=size||info.erase!=0x20000||info.page!=2048||info.oob!=32||(writing&&!(info.flags&0x400))){sc(6,fd,0,0);return -1;}
 {u64 offset;for(offset=0;offset<size;offset+=0x20000)if(sc(54,fd,0x40084d0b,(long)&offset)!=0){sc(6,fd,0,0);return -1;}}
 return fd;
}
static int copydevice(const char*component,const char*file,int writing)
{
 u32 size,off,i;long fd,f;char permission[4];
 if(finddevice(component,&size)<0)return error("MAINTENANCE_PARTITION_UNAVAILABLE");
 if(writing){
  f=sc(5,(long)"/sys/module/hg633_data_ubi/parameters/main_write_enable",0,0);if(f<0)return error("MAIN_WRITE_WINDOW_CLOSED");
  i=sc(3,f,(long)permission,3);sc(6,f,0,0);if(i<1||permission[0]!='1')return error("MAIN_WRITE_WINDOW_CLOSED");
 }
 fd=partition(component,writing);if(fd<0)return error("PARTITION_NAME_GEOMETRY_OR_BAD_BLOCK_CHECK_FAILED");
 f=sc(5,(long)file,writing?0:(1|64|128),0600);if(f<0)return error("FILE_OPEN_FAILED");
 if(writing&&!regular_size(f,size))return error("PAYLOAD_LENGTH_FAILED");
 for(off=0;off<size;off+=2048){
  if(writing){
   struct erase erase;if(!(off&0x1ffff)){erase.start=off;erase.length=0x20000;if(sc(54,fd,0x40084d02,(long)&erase))return error("MAIN_ERASE_FAILED");}
   if(!transfer(f,buffer,2048,0)||!seek(fd,off)||!transfer(fd,buffer,2048,1))return error("MAIN_PROGRAM_FAILED");
   if(!seek(fd,off)||!transfer(fd,verify,2048,0))return error("MAIN_READBACK_FAILED");
   for(i=0;i<2048;i++)if(buffer[i]!=verify[i])return error("MAIN_READBACK_MISMATCH");
  }else if(!transfer(fd,buffer,2048,0)||!transfer(f,buffer,2048,1))return error("MAIN_BACKUP_READ_FAILED");
 }
 sc(6,f,0,0);sc(6,fd,0,0);sc(36,0,0,0);say(writing?"MAIN_PROGRAM_AND_FULL_PAGE_READBACK_PASSED\n":"MAIN_READ_ONLY_BACKUP_PASSED\n");return 0;
}
int main(int argc,char**argv)
{
 if(argc==2&&eq(argv[1],"--self-test")){if(crc(~0U,(const u8*)"123456789",9)!=0x340bc6d9)return 1;say("MAIN_FLASH_HELPER_SELFTEST_OK; no device access\n");return 0;}
 if((argc==4||argc==5)&&eq(argv[1],"--check-images"))return imagecheck(argv[2],argv[3],argc==5?argv[4]:0);
 if(argc==4&&eq(argv[1],"--read"))return copydevice(argv[2],argv[3],0);
 if(argc==4&&eq(argv[1],"--write"))return copydevice(argv[2],argv[3],1);
 return error("Usage: --check-images BOOT TAG [OLD_TAG] | --read boot|tag OUTPUT | --write boot|tag INPUT");
}
__asm__(".text\n.align 2\n.global _start\n.type _start,%function\n_start:\nldr r0,[sp]\nadd r1,sp,#4\nbl main\nmov r7,#1\nsvc 0\nb .\n");
