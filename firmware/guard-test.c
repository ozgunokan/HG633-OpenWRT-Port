#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include "hg633_test_guard.h"
int hg633_allow_test_write;
int hg633_main_write;
static int reference(uint64_t a,uint64_t n)
{
 if(hg633_allow_test_write==1 && a>=0x580000 && a<0x2460000 && n<=0x2460000-a)return 1;
 if(hg633_main_write==1 && n && ((a>=0x20000&&a<0x40000&&n<=0x40000-a)||(a>=0x160000&&a<0x560000&&n<=0x560000-a)))return 1;
 return 0;
}
int main(void)
{
 uint64_t state=77338492,a,n;unsigned checks=0,i,j,k;
 const uint64_t boundary[]={0,1,0x1ffff,0x20000,0x3ffff,0x40000,0x15ffff,0x160000,0x55ffff,0x560000,0x57ffff,0x580000,0x245ffff,0x2460000,0x8000000,UINT64_MAX};
 for(hg633_allow_test_write=0;hg633_allow_test_write<=1;hg633_allow_test_write++)
 for(hg633_main_write=0;hg633_main_write<=1;hg633_main_write++) {
  for(i=0;i<sizeof(boundary)/sizeof(boundary[0]);i++)for(j=0;j<sizeof(boundary)/sizeof(boundary[0]);j++) {
   a=boundary[i];n=boundary[j];assert(!!hg633_test_span_ok(a,n)==reference(a,n));checks++;
  }
  for(k=0;k<250000;k++) {
   state=state*6364136223846793005ULL+1;a=(k%2)?state%0x9000000:state;
   state=state*6364136223846793005ULL+1;n=(k%3)?state%0x500000:state;
   assert(!!hg633_test_span_ok(a,n)==reference(a,n));checks++;
  }
  for(i=0;i<65536;i++)assert(!!hg633_test_page_ok(i)==reference((uint64_t)i<<11,2048));
  assert(!hg633_data_page_ok(0x160000>>11));assert(!hg633_data_page_ok(0x20000>>11));
 }
 printf("MAIN_DATA_GUARD_CHECKS_PASSED checks=%u plus all 128MiB page boundaries, zero lengths and uint64 overflow\n",checks);
 return 0;
}
