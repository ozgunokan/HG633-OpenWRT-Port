from pathlib import Path
import single_block as single
import subprocess,hashlib,json
root=Path.home()/'hg633/hg633-persistent-kernel'
kit=Path(__file__).resolve().parent
files=single.transform(root/'drivers/mtd/hinand')
single.audit(files)
for key,data in list(files.items()):
 t=data.decode('latin1')
 t=t.replace('0x00580000ULL','0x00580000ULL').replace('0x005a0000ULL','0x02460000ULL')
 t=t.replace('hg633_data_oob_fixed','hg633_data_ubi').replace('hg633-data-write-test','hg633-data-ubi')
 if key=='hi_nand.c':
  t=t.replace('.offset = 0x00580000,','.offset = 0x00580000,').replace('.size = 0x00020000,','.size = 0x01ee0000,')
  t=t.replace('if (((hg633_metadata[298 + (44 >> 2)] >> ((44 & 3) * 2)) & 3) != 0)','if (0) /* Existing BBT is retained and respected, not required to be all good. */')
 if key=='hi_nand_drv.c':
  t=t.replace('ui_dst_addr != (HG633_TEST_START >> 11)','(ui_dst_addr & 63) != 0')
 if key=='hi_nand_mtd.c':
  t=t.replace('pst_erase_info->addr != HG633_TEST_START','(pst_erase_info->addr & 0x1ffff) != 0')
  t=t.replace('pst_erase_info->len != 0x20000','(pst_erase_info->len & 0x1ffff) != 0 || !pst_erase_info->len')
 t=t.replace('module_param_named(allow_test_write,','module_param_named(enable_write,')
 files[key]=t.encode('latin1')
# Restore the vendor's real bad-block persistence path, bounded to DATA.
# The generic OOB user APIs remain disabled; only all-zero BBM writes exist.
restored_bad={
 'hi_nand.c':['hi_nand_block_markbad'],
 'hi_nand_bbt.c':['hi_nand_bbt_block_markbad'],
 'hi_nand_mtd.c':['hi_nand_mtd_block_markbad'],
 'hi_nand_drv.c':['hi_nand_drv_write_oob'],
}
for file,names in restored_bad.items():
 t=files[file].decode('latin1')
 if file=='hi_nand_bbt.c':t='#include "hg633_test_guard.h"\n'+t
 original=(root/'drivers/mtd/hinand'/file).read_bytes().decode('latin1').replace('\r\n','\n')
 for name in names:
  fn=single.base.function_pattern(name).search(original).group()
  if name=='hi_nand_drv_write_oob':
   body=r'''
    unsigned int hg633_oob_index;
    if (!hg633_test_page_ok(ui_dst_addr) || (ui_dst_addr&63) || hg633_dma_stuck)return -EROFS;
    for(hg633_oob_index=0;hg633_oob_index<32;hg633_oob_index++)if(puc_buf[hg633_oob_index]!=0)return -EROFS;
'''
   marker='    /* copy data from dma buffer to oob buffer */'
   assert marker in fn
   fn=fn.replace(marker,body+marker)
   fn=fn.replace('    return ret;', '''    if(ret)return ret;
    ret=hi_nand_drv_read_oob(pst_host,pst_chip->puc_oob_poi,ui_dst_addr);
    if(ret)return ret;
    for(hg633_oob_index=0;hg633_oob_index<32;hg633_oob_index++)if(pst_chip->puc_oob_poi[hg633_oob_index]!=0)return -EIO;
    return 0;''')
  else:
   arg='ui_addr' if name=='hi_nand_block_markbad' else 'ui_block_addr' if name=='hi_nand_bbt_block_markbad' else 'ull_block_addr'
   pos=fn.index('{')+1
   fn=fn[:pos]+'\n    if (!hg633_test_span_ok('+arg+',0x20000) || ('+arg+' & 0x1ffff))return -EROFS;\n'+fn[pos:]
  t=single.base.replace_function(t,name,fn)
 files[file]=t.encode('latin1')
for file,names in single.base.BLOCKED.items():
 for name in names:
  fn=single.base.function_pattern(name).search(files[file].decode('latin1')).group()
  if name in restored_bad.get(file,[]) or name in single.RESTORE.get(file,[]):
   assert 'hg633_test_' in fn,name
  else:
   assert fn[fn.index('{'):].strip()=='{\n    /* HG633 RO: mutation disabled. */\n    return -EROFS;\n}',name
assert b'0x00580000ULL' in files['hg633_test_guard.h'] and b'0x02460000ULL' in files['hg633_test_guard.h']
assert b'.size = 0x01ee0000,' in files['hi_nand.c']
assert files['Makefile'].count(b'hi_nand_check.o')==1
out=kit/'nand-module';out.mkdir(exist_ok=True)
for n,d in files.items():(out/n).write_bytes(d)
config=(root/'.config').read_bytes()
p=subprocess.run(['make','-C',str(root),'M='+str(out),'ARCH=arm','CROSS_COMPILE=arm-linux-gnueabi-','STAGING_INC_DIR='+str(root/'include'),'HOSTCFLAGS=-O2 -fcommon','LDFLAGS_BUILD_ID=','-j2','modules'],stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
(kit/'nand-build.log').write_bytes(p.stdout);print(p.stdout.decode(errors='replace')[-1400:]);assert p.returncode==0 and b'undefined!' not in p.stdout
assert config==(root/'.config').read_bytes()
ko=out/'hg633_data_ubi.ko';print('NAND_MODULE_SHA256='+hashlib.sha256(ko.read_bytes()).hexdigest())
(kit/'nand-audit.json').write_text(json.dumps({'start':'0x580000','end':'0x2460000','data_only':True,'oob_mutations':'generic APIs blocked; native all-zero bad-block marker only, DATA-scoped','default_read_only':True,'config_unchanged':True,'sha256':hashlib.sha256(ko.read_bytes()).hexdigest()},indent=2))
