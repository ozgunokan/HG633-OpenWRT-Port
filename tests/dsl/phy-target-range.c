/* Parser/codec only: never opens netlink or changes a line. */
#define main hg633_phy_program_main
#include "../../main/native/dsl-phy.c"
#undef main
#include <assert.h>
int main(void){
 for(int i=0;i<=45;i++){
  char text[8];snprintf(text,sizeof(text),"%d",i);assert(target_value(text)==i);
  unsigned char original[4]={1,0,0,45},next[4];memcpy(next,original,4);be16(next+2,(unsigned)i);
  assert(rd16(next+2)==(unsigned)i&&next[0]==original[0]&&next[1]==original[1]);
 }
 const char *bad[]={"","46","99","100","65535","00","01","045","-1","+1","1.0","1e1"," 1","1 ","auto"};
 for(unsigned i=0;i<sizeof(bad)/sizeof(bad[0]);i++)assert(target_value(bad[i])==-1);
 assert(MAX_TRAINING_TARGET==45);
 puts("PHY_TARGET_0_TO_45_PARSER_AND_BE16_PRESERVATION_PASSED");return 0;
}
