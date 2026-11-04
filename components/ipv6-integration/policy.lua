-- Candidate-only policy generator. IPv4 rules are never read or replaced.
local M={}
local function interface(s)
    assert(type(s)=="string" and #s>0 and #s<=15 and s:match("^[%w_.%-]+$"),"invalid interface")
    return s
end
function M.firewall(wan,lan,snapshot)
    wan,lan=interface(wan),interface(lan)
    assert(wan~=lan,"WAN/LAN must differ")
    local r={"*filter",":INPUT DROP [0:0]",":FORWARD DROP [0:0]",":OUTPUT ACCEPT [0:0]",
        ":HG633_V6_IN - [0:0]",":HG633_V6_OUT - [0:0]",":HG633_V6_LAN - [0:0]",
        "-A INPUT -i lo -j ACCEPT",
        "-A INPUT -m conntrack --ctstate INVALID -j DROP",
        "-A FORWARD -m conntrack --ctstate INVALID -j DROP",
        "-A INPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT",
        "-A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT",
        "-A INPUT -i "..lan.." -j ACCEPT",
        "-A INPUT -i "..wan.." -p udp --sport 547 --dport 546 -j ACCEPT"}
    for t=1,4 do
        r[#r+1]="-A INPUT -i "..wan.." -p ipv6-icmp --icmpv6-type "..t.." -j ACCEPT"
        r[#r+1]="-A FORWARD -i "..wan.." -o "..lan.." -p ipv6-icmp --icmpv6-type "..t.." -j ACCEPT"
    end
    r[#r+1]="-A INPUT -i "..wan.." -s fe80::/10 -p ipv6-icmp --icmpv6-type 134 -m hl --hl-eq 255 -j ACCEPT"
    for _,t in ipairs({135,136}) do
        r[#r+1]="-A INPUT -i "..wan.." -p ipv6-icmp --icmpv6-type "..t.." -m hl --hl-eq 255 -j ACCEPT"
    end
    local custom=snapshot.firewall_rules or {input={},outbound={},inbound={}}
    for _,v in ipairs({{custom.input,'HG633_V6_IN'},{custom.outbound,'HG633_V6_OUT'},{custom.inbound,'HG633_V6_LAN'}})do
        for _,rule in ipairs(v[1])do assert(not rule:find('[\r\n%z]'),'invalid IPv6 rule');r[#r+1]='-A '..v[2]..rule end
    end
    r[#r+1]='-A INPUT -i '..wan..' -j HG633_V6_IN'
    r[#r+1]='-A HG633_V6_OUT -j ACCEPT'
    if snapshot.lan then
        -- snapshot comes only from plan.lua, never interpolate raw hook variables.
        assert(snapshot.lan.prefix:match("^[%x:]+/64$"),"invalid planned LAN prefix")
        r[#r+1]="-A FORWARD -i "..lan.." -o "..wan.." -s "..snapshot.lan.prefix.." -j HG633_V6_OUT"
        r[#r+1]="-A FORWARD -i "..wan.." -o "..lan.." -d "..snapshot.lan.prefix.." -j HG633_V6_LAN"
    end
    r[#r+1]="COMMIT"
    return table.concat(r,"\n").."\n"
end
function M.radvd(lan,snapshot,default_route)
    lan=interface(lan)
    assert(snapshot.lan,"delegated /64 required")
    local p=snapshot.lan
    assert(p.prefix:match("^[%x:]+/64$"))
    local function life(n)
        assert(type(n)=="number" and n>=0 and n<=4294967295 and n==math.floor(n))
        return n==4294967295 and "infinity" or string.format("%.0f",n)
    end
    local r={"interface "..lan.." {", "  AdvSendAdvert on;", "  MinRtrAdvInterval 10;",
        "  MaxRtrAdvInterval 30;", "  AdvDefaultLifetime "..(default_route and "90" or "0")..";",
        "  RemoveAdvOnExit on;", "  prefix "..p.prefix.." {", "    AdvOnLink on;", "    AdvAutonomous on;",
        "    AdvPreferredLifetime "..life(p.preferred)..";", "    AdvValidLifetime "..life(p.valid)..";",
        "    DecrementLifetimes on;", "    DeprecatePrefix on;", "  };"}
    local dns={}
    for _,address in ipairs(snapshot.dns or {}) do
        assert(address:match("^[%x:]+$"),"invalid planned DNS address")
        if #dns<3 then dns[#dns+1]=address end
    end
    if #dns>0 then
        r[#r+1]="  RDNSS "..table.concat(dns," ").." { AdvRDNSSLifetime 60; FlushRDNSS on; };"
    end
    r[#r+1]="};"
    return table.concat(r,"\n").."\n"
end
return M
