"""Compile the shipped reset page with the actual old ARM LuCI parser."""
from pathlib import Path
import os,subprocess
def test(repo,arm,output):
    view=repo/'main/payload/usr/lib/lua/luci/view/hg633/settings.htm'
    assert b'\r'not in view.read_bytes(),'Old LuCI rejects CRLF literals in templates'
    script=output/'reset-template-check.lua'
    script.write_text("local f,n,e=require'luci.template.parser'.parse(arg[1]);assert(type(f)=='function',tostring(n)..':'..tostring(e));print('RESET_TEMPLATE_REAL_ARM_LUCI_COMPILE_OK')")
    env=dict(os.environ,LUA_PATH=str(arm/'usr/lib/lua/?.lua')+';'+str(arm/'usr/lib/lua/?/init.lua'),LUA_CPATH=str(arm/'usr/lib/lua/?.so'),LD_LIBRARY_PATH=str(arm/'lib')+':'+str(arm/'usr/lib'))
    subprocess.run(['qemu-arm','-L',str(arm),str(arm/'usr/bin/lua'),str(script),str(view)],env=env,check=True)
