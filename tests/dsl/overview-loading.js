const fs=require('fs'),vm=require('vm'),assert=require('assert');
const file=process.argv[2]||'main/payload/usr/lib/lua/luci/view/hg633/overview.htm';
let code=fs.readFileSync(file,'utf8').match(/<script>\s*([\s\S]*?)<\/script>/)[1];
const initial={available:true,ready:true,synchronized:true,state:'ShowTime',downstream:'66000 kbps',upstream:'15000 kbps',firmware:'1.02.39'};
code=code.replace(/var endpoint=<%[\s\S]*?%>;/,'var endpoint="general";').replace(/var dslEndpoint=<%[\s\S]*?%>;/,'var dslEndpoint="dsl";').replace(/var initialDSL=<%[\s\S]*?%>;/,'var initialDSL='+JSON.stringify(initial)+';').replace(/var dslWan=<%[\s\S]*?%>;/,'var dslWan="pppoe-wan";');
class Element{constructor(){this.children=[];this.style={}}set textContent(v){this.text=String(v);this.children=[]}get textContent(){return this.text||''}get firstChild(){return this.children[0]}appendChild(x){this.children.push(x);return x}removeChild(x){this.children.splice(this.children.indexOf(x),1)}}
const ids={},pending=[],timers=[];
const document={getElementById(id){return ids[id]||(ids[id]=new Element())},createElement(){return new Element()}};
function XMLHttpRequest(){this.open=(method,url)=>this.url=url;this.send=()=>pending.push(this)}
vm.runInNewContext(code,{document,XMLHttpRequest,JSON,Math,Date,setTimeout(fn,delay){timers.push({fn,delay})}});
assert.equal(ids['dsl-downstream'].textContent,'66000 kbps');
assert.equal(pending.length,2);const fast=pending.find(x=>x.url==='dsl'),slow=pending.find(x=>x.url==='general');
assert(fast&&slow);assert.equal(fast.timeout,5000);
fast.status=200;fast.responseText=JSON.stringify({dsl:{...initial,downstream:'67000 kbps',refreshing:true},wan_device:'pppoe-wan'});fast.onload();
assert.equal(ids['dsl-downstream'].textContent,'67000 kbps');assert.equal(timers[0].delay,1500);
// The full dashboard remains pending; the DSL card has already updated.
fast.status=500;fast.responseText='invalid';fast.onload();assert.equal(ids['dsl-downstream'].textContent,'67000 kbps');assert.equal(timers[1].delay,5000);
console.log('DSL_OVERVIEW_INDEPENDENT_RENDER_PASSED');

const dashboard={wan_protocol:'pppoe',wan_device:'pppoe-wan',wan:'CONNECTED',wanip:'192.0.2.1',uptime:100,kernel:'2.6.30',load:'0 0 0',memory:{total:1,free:1},storage:{total:1,used:0},ports:[],radios:[],leases:[],ipv6:{state:'ROUTED',connected:true,wan_addresses:['2001:db8:1::2/64'],lan_addresses:['2001:db8:2::1/64'],lan_prefix:'2001:db8:2::/64'}};
slow.status=200;slow.responseText=JSON.stringify(dashboard);slow.onload();
assert.equal(ids['ipv6-state'].textContent,'Connected');assert.equal(ids['wan-ipv6'].textContent,'2001:db8:1::2/64');assert.equal(ids['lan-ipv6'].textContent,'2001:db8:2::1/64');assert.equal(ids['lan-prefix6'].textContent,'2001:db8:2::/64');
dashboard.ipv6={state:'DISABLED'};slow.responseText=JSON.stringify(dashboard);slow.onload();assert.equal(ids['ipv6-state'].textContent,'Disabled');assert.equal(ids['wan-ipv6'].textContent,'Not assigned');assert.equal(ids['lan-prefix6'].textContent,'Not delegated');
console.log('OVERVIEW_IPV6_ADDRESSES_PREFIX_AND_DISABLED_STATE_PASSED');

assert.equal(ids['ipv6-state-row'].hidden,true);assert.equal(ids['wan-ipv6-row'].hidden,true);assert.equal(ids['lan-ipv6-row'].hidden,true);
dashboard.ipv6={state:'WAITING_FOR_PREFIX',connected:false,wan_addresses:['2001:db8:1::2/64'],lan_addresses:['fd12:3456::1/64']};dashboard.leases=[{name:'client',ip:'192.0.2.10',mac:'02:00:00:00:00:01',ipv6:['fd12:3456::2','2001:db8:2::2']}];slow.responseText=JSON.stringify(dashboard);slow.onload();
assert.equal(ids['ipv6-state-row'].hidden,true);assert.equal(ids['wan-ipv6-row'].hidden,true);assert.equal(ids['lan-ipv6-row'].hidden,false);assert.equal(ids['lease-ipv6-header'].hidden,false);assert.equal(ids.leases.children[0].children[2].textContent,'fd12:3456::2\n2001:db8:2::2');
dashboard.leases=[];slow.responseText=JSON.stringify(dashboard);slow.onload();assert.equal(ids['lease-ipv6-header'].hidden,true);assert.equal(ids['lease-title'].textContent,'Active DHCP leases');
console.log('OVERVIEW_IPV6_VISIBILITY_LOCAL_LAN_AND_CLIENT_TABLE_PASSED');

// Actual legacy Lua JSON shape after disconnect: empty tables encode as {}.
// IPv6 being absent must not abort the remaining local dashboard sections.
dashboard.ipv6={state:'WAITING_IPV6CP',connected:false,wan_addresses:{},lan_addresses:{}};
dashboard.ports=[{name:'LAN4',role:'LAN',device:'eth0.5',link:true}];
dashboard.radios=[{band:'5 GHz',ssid:'Test radio',channel:'36',security:'WPA2-CCMP'}];
dashboard.leases=[{name:'Test PC',ip:'192.0.2.10',mac:'02:00:00:00:00:01',ipv6:{}}];
slow.responseText=JSON.stringify(dashboard);slow.onload();
assert.equal(ids['dashboard-error'].hidden,true);
assert.equal(ids['wan-ipv6-row'].hidden,true);
assert.equal(ids.ports.children[0].children[3].textContent,'Connected');
assert.equal(ids.radios.children[0].children[1].children[0].textContent,'Test radio');
assert.equal(ids.leases.children[0].children[0].textContent,'Test PC');
assert.equal(ids['lease-count'].textContent,'1 device');
dashboard.ports={};dashboard.radios={};dashboard.leases={};
slow.responseText=JSON.stringify(dashboard);slow.onload();
assert.equal(ids['dashboard-error'].hidden,true);
assert.equal(ids.radios.children[0].textContent,'No active radio summary');
assert.equal(ids.leases.children[0].children[0].textContent,'No DHCP leases yet');
assert.equal(ids['lease-count'].textContent,'0 devices');
dashboard.ipv6={state:'ROUTED',connected:true,wan_addresses:['2001:db8::2/64'],lan_addresses:['2001:db8:1::1/64']};
slow.responseText=JSON.stringify(dashboard);slow.onload();
assert.equal(ids['wan-ipv6-row'].hidden,false);assert.equal(ids['wan-ipv6'].textContent,'2001:db8::2/64');
console.log('OVERVIEW_REAL_LUA_EMPTY_OBJECT_OFFLINE_LOCAL_STATUS_AND_RECONNECT_PASSED');
dashboard.ipv6={state:'WAITING_IPV6CP',connected:false,wan_addresses:{},lan_addresses:{}};
dashboard.leases=[{name:'Local PC',ip:'192.0.2.10',mac:'02:00:00:00:00:01',ipv6:['fe80::10']}];
slow.responseText=JSON.stringify(dashboard);slow.onload();
assert.equal(ids['ipv6-state-row'].hidden,true);assert.equal(ids['lease-ipv6-header'].hidden,false);
assert.equal(ids.leases.children[0].children[2].textContent,'fe80::10');
console.log('OVERVIEW_LINK_LOCAL_CLIENT_WITHOUT_WAN_IPV6_PASSED');
if(process.argv[3]){
 const live=JSON.parse(fs.readFileSync(process.argv[3],'utf8'));
 slow.responseText=JSON.stringify(live);slow.onload();
 assert.equal(ids['dashboard-error'].hidden,true);
 assert.equal(ids.ports.children.length,Array.isArray(live.ports)?live.ports.length:0);
 assert.equal(ids['lease-count'].textContent,(Array.isArray(live.leases)?live.leases.length:0)+((live.leases||[]).length===1?' device':' devices'));
 console.log('OVERVIEW_CAPTURED_LIVE_API_RESPONSE_RENDER_PASSED');
}
