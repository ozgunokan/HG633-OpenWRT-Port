const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');
const cells=['protocol','state','carrier','uptime','mac','rx','tx','ip','gateway','ipv6','prefixes','gateway6','dns4','dns6'];
const nodes=new Map();
for(const name of ['lan','wan','wan6','management']){
 const sub=new Map();for(const k of cells){sub.set('[data-value='+k+']',{});sub.set('[data-row='+k+']',{});}
 for(const k of ['dns4','dns6'])sub.set('[data-row='+k+']>span:first-child',{});for(const k of ['.interface-device','.interface-members'])sub.set(k,{});
 sub.set('.interface-identity',{classList:{toggle(){}}});nodes.set('interface-'+name,{querySelector:k=>{assert(sub.has(k),k);return sub.get(k);}});
}
for(const id of ['interfaces-refresh','interfaces-error'])nodes.set(id,{});
let request;
class XHR{open(){}send(){request=this;}}
const context=vm.createContext({document:{getElementById:id=>{assert(nodes.has(id),id);return nodes.get(id);}},XMLHttpRequest:XHR,setInterval(){}});
const script=[...html.matchAll(/<script[^>]*>([\s\S]*?)<\/script>/g)][0][1].replace(/<%[\s\S]*?%>/g,'null');vm.runInContext(script,context);
request.status=200;request.responseText=JSON.stringify({devices:{'br-lan':{up:true,ip:'192.168.50.1',netmask:'255.255.255.0',ports:['eth0.3','eth0.4','eth0.5','wl0'],counters:{}},'pppoe-wan':{up:true,ip:'192.0.2.1',netmask:'255.255.255.255',counters:{rx_bytes:100,rx_packets:2}}},interfaces:[{name:'lan',device:'br-lan',protocol:'Static address',ipv6:['2001:db8:100::1/64'],prefixes:['2001:db8:100::/64']},{name:'wan',device:'pppoe-wan',protocol:'PPPoE',connected6:true,dns4:['192.0.2.53'],dns6:['2606:4700:4700::1111'],ipv6:['2001:db8:1::123/64']},{name:'wan6',device:'pppoe-wan',protocol:'DHCPv6 client',connected6:true,ipv6:['2001:db8:1::123/64'],prefixes:['2001:db8:100::/56'],dns6:['2606:4700:4700::1111']}]});request.onload();
const get=(name,k)=>nodes.get('interface-'+name).querySelector('[data-value='+k+']');
assert.equal(get('lan','ipv6').textContent,'2001:db8:100::1/64');assert.equal(get('lan','prefixes').textContent,'2001:db8:100::/64');
assert.equal(get('wan','ipv6').textContent,'2001:db8:1::123/64');assert.equal(get('wan6','prefixes').textContent,'2001:db8:100::/56');assert.equal(get('wan6','dns6').textContent,'2606:4700:4700::1111');
assert.equal(nodes.get('interface-wan6').querySelector('[data-row=ip]').hidden,true);
assert.equal(nodes.get('interfaces-error').hidden,true);
assert.equal(nodes.get('interface-lan').querySelector('[data-row=gateway]').hidden,true);
assert.equal(nodes.get('interface-lan').querySelector('[data-row=dns6]').hidden,true);
assert.equal(nodes.get('interface-wan6').querySelector('[data-row=dns6]').hidden,false);
assert(html.includes("'wan6'"));assert(html.includes('var(--card'));
console.log('INTERFACES_IPV6_WAN_LAN_PREFIX_AND_WAN6_RENDER_PASSED');

assert(!html.includes("'management'"));assert(nodes.get('interface-lan').querySelector('.interface-members').textContent.includes('LAN3'));
console.log('LAN3_NORMAL_LAN_AND_NO_MANAGEMENT_CARD_PASSED');

assert.equal(get('wan','dns4').textContent,'192.0.2.53');assert.equal(nodes.get('interface-wan6').hidden,false);
const offline=JSON.parse(request.responseText);for(const i of offline.interfaces)if(i.name!=='lan')i.connected6=false;
offline.interfaces[0].ipv6=['fd12:3456::1/64'];request.responseText=JSON.stringify(offline);request.onload();
assert.equal(nodes.get('interface-wan6').hidden,true);for(const k of ['ipv6','gateway6','dns6'])assert.equal(nodes.get('interface-wan').querySelector('[data-row='+k+']').hidden,true);
assert.equal(nodes.get('interface-lan').querySelector('[data-row=ipv6]').hidden,false);assert.equal(get('lan','ipv6').textContent,'fd12:3456::1/64');assert.equal(nodes.get('interface-wan').querySelector('[data-row=dns4]').hidden,false);
offline.interfaces[1].connected6=true;offline.interfaces[2].connected6=true;request.responseText=JSON.stringify(offline);request.onload();assert.equal(nodes.get('interface-wan6').hidden,false);assert.equal(nodes.get('interface-wan').querySelector('[data-row=dns6]').hidden,false);
console.log('INTERFACES_IPV4_DNS_IPV6_LOSS_RECONNECT_AND_LOCAL_LAN_PASSED');
