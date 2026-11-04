"""Create an isolated IPv6 candidate DATA overlay; never install on a device.
Native inputs, candidate kernel identity and boot image must be staged separately.
"""
from pathlib import Path
import argparse,hashlib,json,shutil

ROOT=Path(__file__).resolve().parents[2]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def replace(text,old,new):
    assert text.count(old)==1, 'Unexpected source context: '+old[:80]
    return text.replace(old,new)

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--output',type=Path,required=True)
    a=p.parse_args();out=a.output.resolve()
    assert not out.exists(),'Use a new candidate directory'
    out.mkdir(parents=True)
    baseline={}
    def source(rel):
        src=ROOT/'main/payload'/rel;baseline[rel]=sha(src)
        return src.read_text(encoding='utf8')
    def write(rel,s):
        dst=out/rel;dst.parent.mkdir(parents=True,exist_ok=True);dst.write_text(s,encoding='utf8',newline='\n')
        if dst.suffix=='.sh' or rel.startswith('usr/sbin/'):
            dst.chmod(0o755)
    rel='usr/lib/lua/luci/model/hg633wan.lua';s=source(rel)
    s=replace(s,'local fields={"uplink"','local fields={"ipv6","uplink"')
    s=replace(s,'function defaults() return {uplink=','function defaults() return {ipv6="0",uplink=')
    anchor='function read(dir)'
    helpers='''local ipv6model="/usr/lib/lua/luci/model/hg633ipv6.lua"
local function ipv6runtime() return dofile(ipv6model) end
function ipv6_supported()
 return fs.access(ipv6model) and fs.readfile("/usr/share/hg633-routing/ipv6-kernel-version")==fs.readfile("/proc/version") or false
end
function ipv6_status()
 local raw=fs.readfile("/tmp/hg633-ipv6/status.json")
 if raw then local ok,s=pcall(require("luci.model.hg633upgradejson").decode,raw);if ok then return s end end
 return {state=ipv6_supported() and "DISABLED" or "UNSUPPORTED_KERNEL"}
end
function ppp6_event(action)
 local runid=fs.readfile(active.."/runid");local c=read(active)
 if not runid or c.ipv6~="1" or c.enabled~="1" or c.protocol~="pppoe" or os.getenv("HG633_PPP_PARAM")~="hg633-"..runid or os.getenv("HG633_PPP_IFACE")~="pppoe-wan" then return end
 if action=="up" then ipv6runtime().attach("pppoe-wan",runid)
 elseif action=="down" then ipv6runtime().detach("pppoe-wan",runid)
 else error("Unknown IPv6CP event") end
end
'''
    s=replace(s,anchor,helpers+anchor)
    s=replace(s,' if c.dns=="" then out[#out+1]="usepeerdns" end',''' if c.ipv6=="1" then
  for _,option in ipairs({"+ipv6","ipv6cp-use-ipaddr"}) do out[#out+1]=option end
 else out[#out+1]="noipv6" end
 if c.dns=="" then out[#out+1]="usepeerdns" end''')
    s=replace(s,'function validate(c)\n','function validate(c)\n if c.ipv6==nil then c.ipv6="0" end\n if c.ipv6~="0" and c.ipv6~="1" then return nil,"Choose disabled or automatic IPv6." end\n if c.ipv6=="1" and (not ipv6_supported() or c.protocol=="bridge") then return nil,"IPv6 routing requires the matching IPv6 kernel and routed WAN mode." end\n')
    s=replace(s,' lan.atomic(active.."/runid",id);stopclient();clearroutes(olddev)',' if fs.access("/tmp/hg633-ipv6/config.json") then ipv6runtime().stop() end\n lan.atomic(active.."/runid",id);stopclient();clearroutes(olddev)')
    s=replace(s,' if c.enabled=="0" then lan.atomic("/tmp/hg633-routing/wan.state","STOPPED\\n");return end',' if c.enabled=="1" and c.ipv6=="1" and c.protocol~="bridge" then ipv6runtime().prepare(link.logical(c),id) end\n if c.enabled=="0" then lan.atomic("/tmp/hg633-routing/wan.state","STOPPED\\n");return end')
    # For Ethernet DHCP/static, RA/DHCPv6 is independent of IPv4 acquisition.
    s=replace(s,' if c.protocol~="static" then\n',' if c.ipv6=="1" and c.protocol~="pppoe" then ipv6runtime().attach(link.logical(c),id) end\n if c.protocol~="static" then\n')
    s=replace(s,' while fs.readfile(active.."/runid")==id and owned(pid) do\n',''' while fs.readfile(active.."/runid")==id and owned(pid) do
  if read(active).ipv6=="1" then
   local ready,reason=pcall(ipv6runtime().sync_ppp,"pppoe-wan",id)
   if not ready then lan.atomic("/tmp/hg633-ipv6/status.json",require("luci.model.hg633upgradejson").encode({state="FAILED",error=tostring(reason)})) end
  end
''')
    write(rel,s)
    rel='usr/lib/lua/luci/controller/hg633wan.lua';s=source(rel)
    s=replace(s,'ipairs({"uplink","dsl_mode","enabled"','ipairs({"ipv6","uplink","dsl_mode","enabled"')
    s=replace(s,'json({state=m.state(),id=','json({ipv6=m.ipv6_status(),state=m.state(),id=')
    write(rel,s)
    rel='usr/sbin/hg633-wan-apply';s=source(rel)
    s=replace(s,'if mode=="--ppp-event"','if mode=="--ppp6-event" then m.ppp6_event(arg[2]);os.exit(0) end\nif mode=="--ppp-event"')
    write(rel,s)
    rel='usr/lib/lua/luci/model/hg633dslwan.lua';s=source(rel)
    s=replace(s,"   run('/bin/sh '..q(base..'/prepare.sh')..' '..q(base),90,true)",'''   local ipv6kernel=fs.readfile('/usr/share/hg633-routing/ipv6-kernel-version')
   if ipv6kernel and ipv6kernel==fs.readfile('/proc/version') and not fs.access('/sys/module/hg633_dsl_compat') then
    run('insmod /lib/modules/hg633-ipv6-dsl-compat.ko',5,true)
   end
   run('/bin/sh '..q(base..'/prepare.sh')..' '..q(base),90,true)''')
    write(rel,s)
    for action in ['up','down']:
        write('usr/share/hg633-routing/ppp6-'+action+'.sh','''#!/bin/sh
HG633_PPP_IFACE="$1"
HG633_PPP_PARAM="$6"
export HG633_PPP_IFACE HG633_PPP_PARAM
exec /usr/bin/lua /usr/sbin/hg633-wan-apply --ppp6-event '''+action+'\n')
    rel='usr/lib/lua/luci/view/hg633/wan-settings.htm';s=source(rel)
    field='''<div class="wan-field" id="wan-ipv6-field"><label for="wan-ipv6">IPv6</label><select id="wan-ipv6"><option value="0"<% if settings.ipv6~='1' then %> selected<% end %>>Disabled</option><option value="1"<% if settings.ipv6=='1' then %> selected<% end %>>Automatic (DHCPv6 and prefix delegation)</option></select><small>Requests an IPv6 prefix from your provider and advertises a /64 to LAN and Wi-Fi. IPv4 stays active. In DSL bridge mode the downstream router manages IPv6.</small><small id="wan-ipv6-status" role="status"></small></div>
'''
    s=replace(s,'<div id="wan-ppp-fields">',field+'<div id="wan-ppp-fields">')
    s=s.replace("['uplink','dsl_mode','protocol'","['ipv6','uplink','dsl_mode','protocol'")
    s=replace(s,"document.getElementById('wan-bridge-fields').hidden=!bridge;","document.getElementById('wan-bridge-fields').hidden=!bridge;document.getElementById('wan-ipv6-field').hidden=bridge;if(bridge)document.getElementById('wan-ipv6').value='0';")
    s=replace(s,"if(!s)return;id=s.id;","if(!s)return;document.getElementById('wan-ipv6-status').textContent=s.ipv6?('IPv6: '+s.ipv6.state+(s.ipv6.lan?' / '+s.ipv6.lan.prefix:'')):'';id=s.id;")
    write(rel,s)
    mapping={'runtime.lua':'usr/lib/lua/luci/model/hg633ipv6.lua',
             'service.lua':'usr/sbin/hg633-ipv6',
             'odhcp6c-hook':'usr/share/hg633-routing/ipv6-odhcp6c-hook.sh'}
    for name in ['plan','policy','engine']:
        mapping[name+'.lua']='usr/lib/lua/luci/model/hg633ipv6'+name+'.lua'
    for name,rel in mapping.items():
        dst=out/rel;dst.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(ROOT/'components/ipv6-integration'/name,dst)
        if name in ['service.lua','odhcp6c-hook']:dst.chmod(0o755)
    report={'status':'ISOLATED_SOURCE_OVERLAY_NOT_DEPLOYABLE_WITHOUT_NATIVE_INPUTS_AND_BOOT_QUALIFICATION',
            'baseline_source_sha256':baseline,'files':{f.relative_to(out).as_posix():sha(f) for f in out.rglob('*') if f.is_file()},
            'not_installed_on_router':True,'hardware_tested':False}
    (out/'overlay-manifest.json').write_text(json.dumps(report,indent=2)+'\n')
    print(json.dumps({'status':report['status'],'source_files':len(report['files'])},indent=2))

if __name__=='__main__':main()
