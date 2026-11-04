const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');
const cells=['protocol','state','carrier','uptime','mac','rx','tx','ip','gateway','ipv6','prefixes','gateway6','dns'];
const nodes=new Map();
for(const name of ['lan','wan','wan6','management']){
 const sub=new Map();for(const k of cells){sub.set('[data-value='+k+']',{});sub.set('[data-row='+k+']',{});}
 sub.set('[data-row=dns]>span:first-child',{});for(const k of ['.interface-device','.interface-members'])sub.set(k,{});
 sub.set('.interface-identity',{classList:{toggle(){}}});nodes.set('interface-'+name,{querySelector:k=>{assert(sub.has(k),k);return sub.get(k);}});
}
for(const id of ['interfaces-refresh','interfaces-error'])nodes.set(id,{});
let request;
class XHR{open(){}send(){request=this;}}
const context=vm.createContext({document:{getElementById:id=>{assert(nodes.has(id),id);return nodes.get(id);}},XMLHttpRequest:XHR,setInterval(){}});
const script=[...html.matchAll(/<script[^>]*>([\s\S]*?)<\/script>/g)][0][1].replace(/<%[\s\S]*?%>/g,'null');vm.runInContext(script,context);
request.status=200;request.responseText=JSON.stringify({devices:{'br-lan':{up:true,ip:'192.168.50.1',netmask:'255.255.255.0',ports:['eth0.3','eth0.4','eth0.5','wl0'],counters:{}},'pppoe-wan':{up:true,ip:'192.0.2.1',netmask:'255.255.255.255',counters:{rx_bytes:100,rx_packets:2}}},interfaces:[{name:'lan',device:'br-lan',protocol:'Static address',ipv6:['2001:db8:100::1/64'],prefixes:['2001:db8:100::/64']},{name:'wan',device:'pppoe-wan',protocol:'PPPoE',ipv6:['2001:db8:1::123/64']},{name:'wan6',device:'pppoe-wan',protocol:'DHCPv6 client',ipv6:['2001:db8:1::123/64'],prefixes:['2001:db8:100::/56'],dns:['2606:4700:4700::1111']}]});request.onload();
const get=(name,k)=>nodes.get('interface-'+name).querySelector('[data-value='+k+']');
assert.equal(get('lan','ipv6').textContent,'2001:db8:100::1/64');assert.equal(get('lan','prefixes').textContent,'2001:db8:100::/64');
assert.equal(get('wan','ipv6').textContent,'2001:db8:1::123/64');assert.equal(get('wan6','prefixes').textContent,'2001:db8:100::/56');assert.equal(get('wan6','dns').textContent,'2606:4700:4700::1111');
assert.equal(nodes.get('interface-wan6').querySelector('[data-row=ip]').hidden,true);
assert.equal(nodes.get('interfaces-error').hidden,true);
assert.equal(nodes.get('interface-lan').querySelector('[data-row=gateway]').hidden,true);
assert.equal(nodes.get('interface-lan').querySelector('[data-row=dns]').hidden,true);
assert.equal(nodes.get('interface-wan6').querySelector('[data-row=dns]').hidden,false);
assert(html.includes("'wan6'"));assert(html.includes('var(--card'));
console.log('INTERFACES_IPV6_WAN_LAN_PREFIX_AND_WAN6_RENDER_PASSED');

assert(!html.includes("'management'"));assert(nodes.get('interface-lan').querySelector('.interface-members').textContent.includes('LAN3'));
console.log('LAN3_NORMAL_LAN_AND_NO_MANAGEMENT_CARD_PASSED');
