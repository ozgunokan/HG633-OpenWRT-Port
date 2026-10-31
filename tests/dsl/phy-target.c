#define main hg633_phy_program_main
#include "../../main/native/dsl-phy.c"
#undef main
#include <assert.h>
int main(void){
 const char *valid[]={"0","1","2","3","4","5","6","7","8","9","10"};
 const char *invalid[]={"","11","-1","01","00","1.0","1e1"," 1","1 ","6;id","100"};
 for(unsigned i=0;i<sizeof(valid)/sizeof(valid[0]);i++){
  assert(target_value(valid[i])==(int)i);unsigned char b[2]={255,255};be16(b,(unsigned)target_value(valid[i]));assert(b[0]==0&&b[1]==i);assert(rd16(b)==i);
 }
 for(unsigned i=0;i<sizeof(invalid)/sizeof(invalid[0]);i++)assert(target_value(invalid[i])==-1);
 puts("PHY_TARGET_RANGE_AND_CODEC_CHECKS_PASSED");return 0;
}
