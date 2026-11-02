/* Test adapter: stdin is a synthetic/private local fixture, never a device. */
#define main factory_rf_program_main
#include "../../components/factory-wifi/factory_rf.c"
#undef main
int main(void){
 unsigned char data[8192];char out[8192];
 if(fread(data,1,sizeof(data),stdin)!=sizeof(data)||fgetc(stdin)!=EOF)return 64;
 if(decode(data,out,16))return 65;
 int n=decode(data,out,sizeof(out));if(!n)return 2;
 return fwrite(out,1,(size_t)n,stdout)==(size_t)n?0:3;
}
