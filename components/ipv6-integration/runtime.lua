-- Isolated IPv6 candidate adapter. Not installed or enabled by source sync.
local fs=require "nixio.fs"
local nixio=require "nixio"
local sys=require "luci.sys"
local json=require "luci.model.hg633upgradejson"
local M={}
local root="/usr/sbin/hg633-ipv6-"
local function component(name) return dofile("/usr/lib/lua/luci/model/hg633ipv6"..name..".lua") end
local state="/tmp/hg633-ipv6"
local ip=state.."/ip -6 "
local function q(s) return "'"..s:gsub("'","'\\''").."'" end
local function run(s) assert(sys.call(s)==0,"IPv6 operation failed: "..s) end
local function atomic(path,data)
    local tmp=path.."."..nixio.getpid()..".new"
    local f=assert(nixio.open(tmp,"w",600));assert(f:writeall(data));f:close()
    assert(fs.rename(tmp,path))
end
local function write(path,value) atomic(path,json.encode(value)) end
local function read(path)
    local s=fs.readfile(path)
    if not s then return nil end
    return json.decode(s)
end
local function now() return assert(tonumber((fs.readfile("/proc/uptime") or ""):match("^([%d%.]+)"))) end
local function validdev(dev)
    assert(type(dev)=="string" and #dev<=15 and dev:match("^[%w_.%-]+$"),"Invalid IPv6 device")
    return dev
end
local function id(s) assert(type(s)=="string" and #s>=8 and #s<=64 and s:match("^%x+$"),"Invalid IPv6 generation");return s end
local function current(wan,generation)
    local c=assert(read(state.."/config.json"),"IPv6 is not prepared")
    assert(c.wan==validdev(wan) and c.generation==id(generation),"Stale IPv6 event")
    return c
end
local function sysctl(dev,key,value)
    validdev(dev)
    assert(({disable_ipv6=true,forwarding=true,accept_ra=true,autoconf=true})[key])
    local p="/proc/sys/net/ipv6/conf/"..dev.."/"..key
    local f=assert(io.open(p,"w"));assert(f:write(tostring(value)));f:close()
end
local function owned(pid,marker)
    return pid and pid:match("^%d+$") and (fs.readfile("/proc/"..pid.."/cmdline") or ""):find(marker,1,true)
end
local function stop_process(pidfile,marker)
    local pid=(fs.readfile(pidfile) or ""):match("^%d+")
    if owned(pid,marker) then
        run("kill -TERM "..pid)
        local deadline=now()+4
        while owned(pid,marker) and now()<deadline do nixio.nanosleep(0,100000000) end
        assert(not owned(pid,marker),"IPv6 process did not stop")
    end
    fs.unlink(pidfile)
end
local function firewall(data)
    atomic(state.."/filter.next",data)
    run(root.."ip6tables-multi restore --modprobe=/bin/true <"..state.."/filter.next")
end
local function load(name,path)
    if not ("\n"..(fs.readfile("/proc/modules") or "")):find("\n"..name.." ",1,true) then run("insmod "..q(path)) end
end
local function linklocal(dev)
    validdev(dev)
    for line in (fs.readfile("/proc/net/if_inet6") or ""):gmatch("[^\n]+") do
        local address,flags,name=line:match("^(%x+)%s+%x+%s+%x+%s+%x+%s+(%x+)%s+(%S+)$")
        if name==dev and address:sub(1,4)=="fe80" and tonumber(flags,16)%128<64 and math.floor(tonumber(flags,16)/8)%2==0 then return true end
    end
    return false
end
local function anylinklocal(dev)
    for line in (fs.readfile("/proc/net/if_inet6") or ""):gmatch("[^\n]+") do
        local address,name=line:match("^(%x+)%s+%x+%s+%x+%s+%x+%s+%x+%s+(%S+)$")
        if name==dev and address:sub(1,4)=="fe80" then return true end
    end
    return false
end
local function enable(dev,ppp)
    sysctl(dev,"disable_ipv6",0);sysctl(dev,"accept_ra",0);sysctl(dev,"autoconf",0)
    sysctl(dev,"forwarding",1)
    -- A link-local address still in DAD (e.g. br-lan's, added by the LAN
    -- client helper during boot) is not usable yet; adding it again fails
    -- with "File exists". Wait for it instead.
    if not ppp and not anylinklocal(dev) then
        local mac=(fs.readfile("/sys/class/net/"..dev.."/address") or ""):match("^([%x:]+)")
        local a={}
        if mac then for byte in mac:gmatch("%x%x") do a[#a+1]=tonumber(byte,16) end end
        assert(#a==6,"No Ethernet address for IPv6 link-local")
        a[1]=a[1]+(math.floor(a[1]/2)%2==0 and 2 or -2)
        local address=string.format("fe80::%x:%x:%x:%x/64",a[1]*256+a[2],a[3]*256+255,254*256+a[4],a[5]*256+a[6])
        run(ip.."addr add "..address.." dev "..q(dev))
    end
    local deadline=now()+8
    while not linklocal(dev) and now()<deadline do nixio.nanosleep(0,100000000) end
    assert(linklocal(dev),"IPv6 link-local DAD did not complete")
end

function M.prepare(wan,generation)
    validdev(wan);id(generation)
    -- Exact candidate identity is staged by the private installer, not guessed
    -- from vermagic or uname -r. This must refuse the current #49 kernel.
    local expected=assert(fs.readfile("/usr/share/hg633-routing/ipv6-kernel-version"),"Missing candidate kernel identity")
    assert(fs.readfile("/proc/version")==expected,"IPv6 tools/modules belong to another kernel")
    assert(not fs.access(state.."/config.json"),"Stop the previous IPv6 generation first")
    fs.mkdir(state,700)
    -- iproute2 2.6.29 dispatches from argv[0]. Keep the package executable
    -- under its approved HG633 name and invoke an owned basename-ip symlink.
    if not fs.readlink(state.."/ip") then
        assert(not fs.access(state.."/ip"),"Unexpected IPv6 ip helper path")
        assert(fs.symlink(root.."ip",state.."/ip"))
    end
    assert(fs.readlink(state.."/ip")==root.."ip","Wrong IPv6 ip helper target")
    local initial={}
    for dev in fs.dir("/proc/sys/net/ipv6/conf") do
        initial[dev]={}
        for _,key in ipairs({"disable_ipv6","forwarding","accept_ra","autoconf"}) do
            local value=assert(fs.readfile("/proc/sys/net/ipv6/conf/"..dev.."/"..key))
            initial[dev][key]=assert(tonumber(value))
        end
    end
    local local_only=initial.all.disable_ipv6==0 and fs.readfile('/tmp/hg633-clients6/stack-owned')=='LOCAL6_V1\n'
    if local_only then
        for dev,values in pairs(initial) do
            if dev~='all' and dev~='default' and dev~='br-lan' and values.disable_ipv6~=1 then local_only=false end
        end
    end
    assert((initial.all.disable_ipv6==1 or local_only) and initial.default.disable_ipv6==1,"Candidate expects an initially disabled or owned LAN-only IPv6 stack")
    for _,module in ipairs({"nf_conntrack_ipv6","xt_conntrack","xt_hl"}) do load(module,"/lib/modules/hg633-ipv6-"..module..".ko") end
    run(root.."ip6tables-multi save --modprobe=/bin/true >"..state.."/filter.before")
    local policy=component("policy")
    firewall(policy.firewall(wan,"br-lan",{}))
    -- This order is essential on 2.6.30: filter first, then all/default before
    -- pppd creates its interface and attempts IPv6CP sif6addr().
    write(state.."/config.json",{wan=wan,generation=generation,initial=initial})
    sysctl("all","accept_ra",0);sysctl("default","accept_ra",0)
    sysctl("all","forwarding",1)
    sysctl("default","forwarding",1)
    sysctl("all","disable_ipv6",0);sysctl("default","disable_ipv6",0)
    sysctl("lo","disable_ipv6",0)
    enable("br-lan",false)
    write(state.."/status.json",{state=wan=="pppoe-wan" and "WAITING_IPV6CP" or "STARTING",wan=wan})
end

function M.event(wan,event)
    local generation=os.getenv("HG633_IPV6_RUN") or ""
    local c=current(wan,generation)
    assert(os.getenv("HG633_IPV6_SESSION")==c.session,"Stale DHCPv6 client session")
    local env={}
    for _,key in ipairs({"ADDRESSES","PREFIXES","RA_ADDRESSES","RA_ROUTES","RA_DNS","RDNSS"}) do
        local value=os.getenv(key) or ""
        assert(#value<=32768 and not value:find("[^\32-\126]"),"Invalid DHCPv6 snapshot")
        env[key]=value
    end
    -- The hook does no network operations and holds no lock. A new hook can
    -- terminate this process safely before or after the atomic publication.
    component("plan").snapshot(env,event,0,0)
    write(state.."/snapshot.json",{env=env,event=event,received=now(),session=c.session})
end

local function backend()
    local b={}
    local firewall_cache,firewall_text
    b.settings=function(desired)
        local fw=require'luci.model.hg633firewall'
        local dir=fs.access(fw.active..'/firewall') and fw.active or fw.configdir
        local text=fs.readfile(dir..'/firewall') or ''
        if text~=firewall_text then firewall_cache=fw.read(dir);firewall_text=text end
        desired.firewall_rules=fw.compile_ipv6(firewall_cache)
        desired.firewall_revision=fs.readfile(fw.active..'/ipv6-revision')
        local settings=require'luci.model.hg633wan6' 
        desired.upstream_dns=settings.selected_dns(settings.read(),desired.dns)
        local text=table.concat(desired.upstream_dns,' ')
        if fs.readfile(state..'/upstream-dns')~=text then atomic(state..'/upstream-dns',text) end
        desired.dns=desired.upstream_dns
        local ok,doh=pcall(require,'luci.model.hg633doh')
        if ok and doh.enabled() then
            local address=desired.lan and desired.lan.address:match('^([^/]+)')
            local a=address and component('plan').address(address)
            address=a and settings.compact(a)
            desired.dns=address and fs.readfile('/tmp/hg633-doh/ipv6-listen')==address and {address} or {}
        end
    end
    b.read_journal=function()return read(state.."/journal.json")end
    b.write_journal=function(v)write(state.."/journal.json",v)end
    b.firewall=firewall
    b.status=function(v)write(state.."/status.json",v)end
    b.stop_ra=function()stop_process(state.."/radvd.pid",root.."radvd")end
    b.ra=function(config)
        atomic(state.."/radvd.conf",config)
        run(root.."radvd -c -C "..state.."/radvd.conf >/dev/null 2>&1")
        local pid=(fs.readfile(state.."/radvd.pid") or ""):match("^%d+")
        if owned(pid,root.."radvd") then run("kill -HUP "..pid)
        else
            run(root.."radvd -n -C "..state.."/radvd.conf -p "..state.."/radvd.pid >"..state.."/radvd.log 2>&1 </dev/null &")
            nixio.nanosleep(0,200000000)
            pid=(fs.readfile(state.."/radvd.pid") or ""):match("^%d+")
            assert(owned(pid,root.."radvd"),"RA daemon failed to start")
        end
    end
    b.add=function(kind,v,replacing)
        validdev(v.device)
        local cmd
        if kind=="addresses" then
            -- All addresses originate in plan.lua. add refuses foreign state;
            -- only a previously journaled address may be replaced on renewal.
            cmd=ip.."addr "..(replacing and "replace " or "add ")..q(v.address).." dev "..q(v.device).." preferred_lft "..v.preferred.." valid_lft "..v.valid
        else
            cmd=ip.."route "..(replacing and "replace " or "add ")..q(v.destination)..(v.gateway and " via "..q(v.gateway) or "").." dev "..q(v.device).." proto 186 metric "..v.metric
        end
        local log=state.."/add.log"
        if sys.call(cmd.." 2>"..log)~=0 then
            local message=fs.readfile(log) or ""
            if not replacing and message:find("File exists",1,true) then return false end
            error(message)
        end
    end
    b.remove=function(kind,v)
        validdev(v.device)
        local cmd
        if kind=="addresses" then cmd=ip.."addr del "..q(v.address).." dev "..q(v.device)
        else cmd=ip.."route del "..q(v.destination)..(v.gateway and " via "..q(v.gateway) or "").." dev "..q(v.device).." proto 186 metric "..v.metric end
        -- Deletion after address/device expiry can legitimately return ENOENT.
        -- Inspect the precise error; do not hide permission/ABI failures.
        local log=state.."/delete.log"
        if sys.call(cmd.." 2>"..log)~=0 then
            local message=fs.readfile(log) or ""
            assert(message:find("Cannot assign requested address",1,true) or message:find("Address not available",1,true) or message:find("No such process",1,true) or message:find("Cannot find device",1,true),message)
        end
    end
    return b
end

function M.monitor(wan,generation,session,adopt)
    local c=current(wan,generation);assert(c.session==session)
    if adopt then
        local old=(fs.readfile(state..'/worker.pid') or ''):match('^%d+$')
        assert(old and not fs.access('/proc/'..old) and fs.access(state..'/worker.lock'),'Only a stopped recorded worker can be adopted')
    else assert(fs.mkdir(state.."/worker.lock",700),"Another IPv6 worker owns this generation") end
    atomic(state.."/worker.pid",tostring(nixio.getpid()))
    local b=backend()
    local engine=component("engine").new(component("plan"),component("policy"),b,wan,"br-lan")
    local ok,err=pcall(function()
        if not adopt then
        sysctl("lo","disable_ipv6",0)
        enable("br-lan",false)
        enable(wan,wan=="pppoe-wan")
        -- Initialize ::1 through the same owned journal, without bouncing lo.
        local start=now();engine.reconcile({PPP_READY=wan=="pppoe-wan" and "1" or "0"},"started",start,start)
        local options=require'luci.model.hg633wan6'.read()
        assert(require'luci.model.hg633wan6'.validate(options))
        run("HG633_IPV6_RUN="..id(generation).." HG633_IPV6_SESSION="..id(session).." "..root.."odhcp6c -N "..q(options.ipv6_address).." -P "..q(options.ipv6_pd=='auto' and '0' or options.ipv6_pd).." -s /usr/share/hg633-routing/ipv6-odhcp6c-hook.sh "..q(wan).." >"..state.."/odhcp6c.log 2>&1 </dev/null & echo $! >"..state.."/odhcp6c.pid")
        nixio.nanosleep(0,200000000)
        end
        local pid=(fs.readfile(state.."/odhcp6c.pid") or ""):match("^%d+")
        assert(owned(pid,root.."odhcp6c"),"DHCPv6 client did not start")
        while not fs.access(state.."/stop") do
            local active=current(wan,generation);assert(active.session==session,"IPv6 session superseded")
            local s=read(state.."/snapshot.json")
            if s and s.session==session then
                s.env.PPP_READY=wan=="pppoe-wan" and linklocal(wan) and "1" or "0"
                engine.reconcile(s.env,s.event,s.received,now())
            end
            assert(owned(pid,root.."odhcp6c"),"DHCPv6 client exited")
            for _,name in ipairs({"worker.log","odhcp6c.log","radvd.log"}) do
                local p=state.."/"..name;local st=fs.stat(p)
                if st and st.size>65536 then
                    -- Truncate the same inode: rename would leave a daemon
                    -- writing to an unlinked file and still consuming tmpfs.
                    local f=assert(nixio.open(p,"w",600));assert(f:writeall("[earlier IPv6 messages rotated]\n"));f:close()
                end
            end
            nixio.nanosleep(1,0)
        end
    end)
    local cleaned,reason=pcall(function()
        stop_process(state.."/odhcp6c.pid",root.."odhcp6c")
        -- Removing the last lo IPv6 address on 2.6.30 flushes host-local
        -- routes for other interfaces, including negotiated PPP link-local.
        -- Keep ::1 during DHCPv6 restarts; full stop owns its final removal.
        engine.stop(true)
    end)
    if not ok or not cleaned then
        -- Failure retains the deny policy. No IPv4 command is issued here.
        pcall(sysctl,wan,"disable_ipv6",1)
        pcall(sysctl,"br-lan","disable_ipv6",1)
        write(state.."/status.json",{state="FAILED",error=tostring(err or reason)})
    end
    fs.unlink(state.."/worker.pid");fs.rmdir(state.."/worker.lock")
    assert(ok and cleaned,tostring(err or reason))
end

function M.sync_ppp(wan,generation)
    assert(wan=="pppoe-wan","Only the owned PPP interface is supported")
    local c=current(wan,generation)
    local index=(fs.readfile("/sys/class/net/"..wan.."/ifindex") or ""):match("^%d+")
    local ready=index and linklocal(wan)
    if fs.access(state.."/worker.lock") and (not ready or c.ppp_index~=index) then M.detach(wan,generation) end
    if ready and not fs.access(state.."/worker.lock") then
        c=current(wan,generation);c.ppp_index=index;write(state.."/config.json",c)
        M.attach(wan,generation)
    elseif not ready then write(state.."/status.json",{state="WAITING_IPV6CP",wan=wan}) end
end

function M.attach(wan,generation)
    local c=current(wan,generation)
    assert(not fs.access(state.."/worker.lock"),"Stop previous IPv6 session before reconnect")
    local j=read(state.."/journal.json")
    local clean=not j or not next(j.routes)
    if j then for key,v in pairs(j.addresses) do
        if key~='lo 0:0:0:0:0:0:0:1/128' or v.device~='lo' or v.pending then clean=false end
    end end
    assert(clean,"Previous IPv6 resources require cleanup")
    c.session=sys.uniqueid(16)
    fs.unlink(state.."/snapshot.json");fs.unlink(state.."/stop")
    write(state.."/config.json",c)
    run("lua /usr/sbin/hg633-ipv6 --monitor "..q(wan).." "..id(generation).." "..id(c.session).." >"..state.."/worker.log 2>&1 </dev/null &")
end

function M.detach(wan,generation)
    current(wan,generation)
    atomic(state.."/stop","1")
    local deadline=now()+12
    while fs.access(state.."/worker.lock") and now()<deadline do nixio.nanosleep(0,100000000) end
    assert(not fs.access(state.."/worker.lock"),"IPv6 worker did not finish cleanup")
end

function M.stop()
    local c=read(state.."/config.json")
    if not c then return end
    M.detach(c.wan,c.generation)
    -- Keep ::1 while lo is still enabled: on 2.6.30 deleting the last address
    -- of lo destroys its IPv6 device (conf/lo disappears) and the next prepare
    -- fails until reboot. Disabling lo below removes ::1 without that.
    component("engine").new(component("plan"),component("policy"),backend(),c.wan,"br-lan").stop(true)
    -- This candidate owns the entire IPv6 stack, initially disabled at boot.
    -- 2.6.30 all.disable_ipv6 is not a propagating handler: disable each device.
    sysctl("default","disable_ipv6",1)
    for dev in fs.dir("/proc/sys/net/ipv6/conf") do
        if dev~="all" and dev~="default" then sysctl(dev,"disable_ipv6",1) end
    end
    sysctl("all","disable_ipv6",1)
    for _,dev in ipairs({"all","default"}) do
        for _,key in ipairs({"forwarding","accept_ra","autoconf"}) do sysctl(dev,key,c.initial[dev][key]) end
    end
    for dev,values in pairs(c.initial) do
        if dev~="all" and dev~="default" and fs.access("/proc/sys/net/ipv6/conf/"..dev) then
            for _,key in ipairs({"forwarding","accept_ra","autoconf"}) do sysctl(dev,key,values[key]) end
        end
    end
    run(root.."ip6tables-multi restore --modprobe=/bin/true <"..state.."/filter.before")
    fs.unlink(state.."/config.json")
    fs.unlink(state.."/upstream-dns")
    -- Preserve local-only LAN IPv6 after stopping ISP IPv6; no WAN enable,
    -- prefix advertisement, default route or forwarding is introduced.
    require('luci.model.hg633clients6').start()
end
return M
