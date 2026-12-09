-- Pure DHCPv6/RA snapshot parser for Lua 5.1. No I/O or shell commands.
-- Lifetimes use monotonic receipt time; replaying a snapshot never renews them.
local M = {}
local INF = 4294967295

local function uint(s, max)
    if type(s) ~= "string" or not s:match("^%d+$") then return nil end
    local n = tonumber(s)
    if not n or n > max then return nil end
    return n
end

function M.address(s)
    if type(s) ~= "string" or #s > 39 or s == "" or s:find("[^%x:]") then return nil end
    local a, b = s:match("^(.-)::(.-)$")
    local function words(part)
        local r = {}
        if part == "" then return r end
        if part:sub(1,1) == ":" or part:sub(-1) == ":" or part:find("::",1,true) then return nil end
        for x in part:gmatch("[^:]+") do
            if #x > 4 then return nil end
            r[#r+1] = tonumber(x,16)
        end
        return r
    end
    local r
    if a then
        local left, right = words(a), words(b)
        if not left or not right or #left+#right >= 8 then return nil end
        r = left
        for _=1,8-#left-#right do r[#r+1]=0 end
        for _,v in ipairs(right) do r[#r+1]=v end
    else
        r = words(s)
        if not r or #r ~= 8 then return nil end
    end
    return r
end

function M.text(a)
    local r = {}
    for i=1,8 do r[i]=string.format("%x",a[i]) end
    return table.concat(r,":")
end

local function masked(a, bits)
    local r = {}
    for i=1,8 do
        local keep = math.max(0,math.min(16,bits-(i-1)*16))
        local unit = 2^(16-keep)
        r[i]=math.floor(a[i]/unit)*unit
    end
    return r
end

local function same(a,b)
    for i=1,8 do if a[i]~=b[i] then return false end end
    return true
end

local function cidr(s, network)
    local ip, bits = s:match("^([^/]+)/(%d+)$")
    local a = M.address(ip)
    bits = uint(bits,128)
    if not a or not bits then return nil end
    if network and not same(a,masked(a,bits)) then return nil end
    return {address=a,bits=bits,text=M.text(a).."/"..bits}
end

function M.network(s)
    local c=cidr(s,false)
    return c and M.text(masked(c.address,c.bits)).."/"..c.bits or nil
end

local function fields(s)
    local r = {}
    for x in (s..","):gmatch("(.-),") do r[#r+1]=x end
    return r
end

local function remaining(s, elapsed)
    local n = uint(s,INF)
    if not n then return nil end
    return n == INF and INF or math.max(0,n-elapsed)
end

local function unicast(a)
    return a[1] < 0xff00 and a[1] ~= 0 and not (a[1]>=0xfe80 and a[1]<=0xfebf)
end

local function entries(s, fn)
    local r = {}
    if type(s)~="string" or #s>32768 then return r end
    for token in s:gmatch("%S+") do
        if #r>=128 then break end
        local value=fn(fields(token))
        if value then r[#r+1]=value end
    end
    return r
end

local function lease(f,elapsed,prefix)
    local c=cidr(f[1] or "",prefix)
    local preferred,valid=remaining(f[2],elapsed),remaining(f[3],elapsed)
    if not c or not unicast(c.address) or not preferred or not valid or valid==0 or preferred>valid then return nil end
    -- Modern odhcp6c emits preferred,valid,T1,T2 before optional metadata.
    if not uint(f[4],INF) or not uint(f[5],INF) then return nil end
    c.preferred,c.valid=preferred,valid
    if prefix then
        if c.bits>64 then return nil end -- cannot advertise SLAAC on a /65+
        for i=6,#f do
            if f[i]:match("^excluded=") then
                local excluded=cidr(f[i]:sub(10),true)
                if not excluded or excluded.bits<=c.bits or not same(masked(excluded.address,c.bits),c.address) then return nil end
                if c.excluded then return nil end
                c.excluded=excluded
            elseif not f[i]:match("^class=%x%x%x%x%x%x%x%x$") then return nil end
        end
    elseif #f~=5 then return nil end
    return c
end

local function subnet(pd)
    local a=masked(pd.address,64)
    if pd.excluded and same(masked(a,math.min(64,pd.excluded.bits)),masked(pd.excluded.address,math.min(64,pd.excluded.bits))) then
        -- Skip the entire excluded subnet, not just its first /64.
        local bits=math.min(pd.excluded.bits,64)
        local index=math.ceil(bits/16)
        a[index]=a[index]+2^(16-(bits-(index-1)*16))
        for i=index,2,-1 do
            if a[i]>=65536 then a[i]=a[i]-65536;a[i-1]=a[i-1]+1 end
        end
        if a[1]>=65536 or not same(masked(a,pd.bits),pd.address) then return nil end
    end
    return M.text(a).."/64",M.text({a[1],a[2],a[3],a[4],0,0,0,1}).."/64"
end

function M.snapshot(env,event,received,now)
    assert(type(received)=="number" and type(now)=="number" and received>=0 and now>=received,"monotonic time required")
    assert(({started=true,["ra-updated"]=true,bound=true,informed=true,updated=true,rebound=true,unbound=true,stopped=true})[event],"unknown event")
    local elapsed=math.floor(now-received)
    local out={addresses={},routes={},dns={},prefixes={},event=event}
    if event~="unbound" and event~="stopped" then
        out.addresses=entries(env.ADDRESSES or "",function(f) return lease(f,elapsed,false) end)
        out.prefixes=entries(env.PREFIXES or "",function(f) return lease(f,elapsed,true) end)
    end
    if event~="stopped" then
        local ra=entries(env.RA_ADDRESSES or "",function(f) return lease(f,elapsed,false) end)
        for _,c in ipairs(ra) do out.addresses[#out.addresses+1]=c end
        out.routes=entries(env.RA_ROUTES or "",function(f)
            local c=cidr(f[1] or "",true)
            local gw=f[2]~="" and M.address(f[2]) or nil
            local valid=remaining(f[3],elapsed)
            local metric=uint(f[4],65535)
            if not c or not valid or valid==0 or not metric or #f~=4 then return nil end
            if f[2]~="" and (not gw or gw[1]<0xfe80 or gw[1]>0xfebf) then return nil end
            return {destination=c.text,gateway=gw and M.text(gw) or nil,valid=valid,metric=metric}
        end)
        local seen={}
        local dns=(event~="unbound" and (env.RDNSS or "") or "").." "..(env.RA_DNS or "")
        if #dns<=32768 then
            for s in dns:gmatch("%S+") do
                local a=M.address(s)
                if a and unicast(a) then
                    local t=M.text(a)
                    if not seen[t] and #out.dns<16 then out.dns[#out.dns+1]=t;seen[t]=true end
                end
            end
        end
    end
    -- Routers often delegate a ULA prefix next to the global one, usually with a
    -- longer lifetime. LAN clients need the global prefix to reach the internet.
    local function global(pd) local w=pd.address and pd.address[1] return w and w>=8192 and w<16384 end
    table.sort(out.prefixes,function(a,b)
        local ga,gb=global(a),global(b)
        if ga~=gb then return ga end
        if a.preferred~=b.preferred then return a.preferred>b.preferred end
        return a.text<b.text
    end)
    for _,pd in ipairs(out.prefixes) do
        local network,address=subnet(pd)
        if network then out.lan={prefix=network,address=address,preferred=pd.preferred,valid=pd.valid};break end
    end
    return out
end

return M
