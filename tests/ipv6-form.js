// Execute the candidate form in a local DOM fixture, without HTTP requests.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');
const elements=new Map([...html.matchAll(/\bid="([^"]+)"/g)].map(m=>[m[1],{value:'',hidden:false,parentNode:{},elements:[],options:[]}]));
for(const id of ['wan-ip','wan-netmask','wan-gateway'])if(!elements.has(id))elements.set(id,{value:''});
const get=id=>{assert(elements.has(id),id);return elements.get(id);};
get('wan-uplink').value='dsl';get('wan-protocol').value='pppoe';
get('wan-protocol').options=['dhcp','pppoe','bridge','static'].map(value=>({value}));
get('wan-ipv6').value='1';get('wan-vlan').value='35';
let submitted;
class XHR {open(){}setRequestHeader(){}send(){}}
const context=vm.createContext({document:{getElementById:get},XMLHttpRequest:XHR,setInterval(){},
 HG633Changes:{handles(){return true;},submit(url,data){submitted=new URLSearchParams(data);}}});
const scripts=[...html.matchAll(/<script[^>]*>([\s\S]*?)<\/script>/g)].map(m=>m[1]).filter(s=>s.includes("form=document.getElementById('wan-form')"));
assert.equal(scripts.length,1);vm.runInContext(scripts[0].replace(/<%[\s\S]*?%>/g,'null'),context);
assert.equal(get('wan-ipv6-field').hidden,false);
get('wan-form').onsubmit({preventDefault(){}});assert.equal(submitted.get('ipv6'),'1');
get('wan-protocol').value='bridge';get('wan-protocol').onchange();
assert.equal(get('wan-ipv6-field').hidden,true);assert.equal(get('wan-ipv6').value,'0');
get('wan-form').onsubmit({preventDefault(){}});assert.equal(submitted.get('ipv6'),'0');
assert.equal(submitted.get('vlan'),'35');assert.equal(submitted.get('bridge_tagged'),'0');
get('wan-protocol').value='pppoe';get('wan-protocol').onchange();
assert.equal(get('wan-ipv6-field').hidden,false);
console.log('IPV6_FORM_AUTO_AND_BRIDGE_SERIALIZATION_PASSED');
