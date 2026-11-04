-- Candidate lifecycle engine; backend owns process, journal and command I/O.
-- A single worker calls this engine. DHCP hooks only publish full snapshots.
local M={}
function M.new(plan,policy,backend,wan,lan)
    local self={}
    local b=backend
    local journal=b.read_journal() or {addresses={},routes={}}
    local last_firewall
    local function apply(kind,key,value)
        -- Write intent before invoking the kernel. Crash recovery can remove an
        -- operation which completed between command execution and journal save.
        local previous=journal[kind][key]
        local replacing=previous~=nil
        value.pending=true
        journal[kind][key]=value
        b.write_journal(journal)
        if b.add(kind,value,replacing)==false then
            -- A refused EEXIST operation never acquired ownership. In
            -- particular, cleanup must not delete a foreign kernel route.
            journal[kind][key]=previous
            b.write_journal(journal)
            error("IPv6 resource already exists outside this journal")
        end
        value.pending=nil
        b.write_journal(journal)
    end
    local function remove(kind,key,value)
        b.remove(kind,value) -- absence is success; other errors must be fatal
        journal[kind][key]=nil
        b.write_journal(journal)
    end
    function self.reconcile(env,event,received,now)
        local desired=plan.snapshot(env,event,received,now)
        if b.settings then b.settings(desired) end
        local addresses={['lo 0:0:0:0:0:0:0:1/128']={device="lo",address="0:0:0:0:0:0:0:1/128",preferred=4294967295,valid=4294967295}}
        local routes={}
        for _,v in ipairs(desired.addresses) do
            addresses[wan.." "..v.text]={device=wan,address=v.text,preferred=v.preferred,valid=v.valid}
        end
        if desired.lan then
            local v=desired.lan
            addresses[lan.." "..v.address]={device=lan,address=v.address,preferred=v.preferred,valid=v.valid}
        end
        local default=false
        for _,v in ipairs(desired.routes) do
            local key=wan.." "..v.destination.." "..(v.gateway or "").." "..v.metric
            local connected=false
            if not v.gateway then
                for _,a in ipairs(desired.addresses) do
                    if plan.network(a.text)==v.destination then connected=true;break end
                end
            end
            -- Assigning a SLAAC /64 creates its kernel-connected route. Do
            -- not add or later delete that implicit route independently.
            if not connected then routes[key]={device=wan,destination=v.destination,gateway=v.gateway,metric=v.metric} end
            if v.destination=="0:0:0:0:0:0:0:0/0" then default=true end
        end
        -- IPv6CP establishes a point-to-point peer. Some PPP providers send
        -- IA_PD without an RA default; keep an owned device route in that case.
        if not default and wan=="pppoe-wan" and env.PPP_READY=="1" then
            routes[wan.." 0:0:0:0:0:0:0:0/0  512"]={device=wan,destination="0:0:0:0:0:0:0:0/0",metric=512}
            default=true
        end
        local prefix=desired.lan and desired.lan.prefix or nil
        -- Withdraw the old advertisement before removing its router address.
        if journal.prefix and journal.prefix~=prefix then
            b.stop_ra()
            journal.prefix=nil;journal.ra_source=nil;b.write_journal(journal)
        end
        local rules=policy.firewall(wan,lan,desired)
        if rules~=last_firewall then b.firewall(rules);last_firewall=rules end
        for k,v in pairs(journal.routes) do if not routes[k] then remove("routes",k,v) end end
        for k,v in pairs(journal.addresses) do if not addresses[k] then remove("addresses",k,v) end end
        local source=tostring(received)..":"..event
        for k,v in pairs(addresses) do
            -- Kernel address lifetimes age independently. Refresh only when a
            -- fresh complete snapshot arrives, not each worker timer tick.
            if not journal.addresses[k] or journal.addresses[k].pending or journal.addresses[k].source~=source then
                v.source=source;apply("addresses",k,v)
            end
        end
        for k,v in pairs(routes) do if not journal.routes[k] or journal.routes[k].pending then apply("routes",k,v) end end
        local dns_signature=table.concat(desired.dns or {},' ')
        if prefix and (journal.ra_source~=source or journal.default~=default or journal.dns_signature~=dns_signature) then
            b.ra(policy.radvd(lan,desired,default))
            journal.prefix=prefix;journal.ra_source=source;journal.default=default
            journal.dns_signature=dns_signature
            b.write_journal(journal)
        end
        b.status({state=prefix and (default and "ROUTED" or "PREFIX_WITHOUT_DEFAULT") or "WAITING_FOR_PREFIX",
                  firewall_revision=desired.firewall_revision,wan=wan,lan=desired.lan,addresses=desired.addresses,routes=desired.routes,dns=desired.dns,upstream_dns=desired.upstream_dns or desired.dns,delegated_prefixes=desired.prefixes})
        return desired
    end
    function self.stop(preserve_loopback)
        b.stop_ra()
        -- Caller disables local IPv6 before restoring its saved filter table.
        for k,v in pairs(journal.routes) do remove("routes",k,v) end
        local kept={}
        for k,v in pairs(journal.addresses) do
            if preserve_loopback and v.device=='lo' then kept[k]=v
            else remove("addresses",k,v) end
        end
        journal={addresses=kept,routes={}}
        b.write_journal(journal)
        b.status({state="STOPPED"})
    end
    return self
end
return M
