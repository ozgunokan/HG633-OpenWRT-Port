const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');
const nodes=new Map([...html.matchAll(/id="([^"]+)"/g)].map(m=>[m[1],{value:'',checked:false,hidden:false,elements:[],textContent:''}]));
const get=id=>{assert(nodes.has(id),id);return nodes.get(id);};let submitted;
get('dns-provider').value='custom';get('dns-transport').value='ipv6';get('dns-url').value='https://cloudflare-dns.com/dns-query';get('dns-primary6').value='2606:4700:4700::1111';
const script=html.match(/<script>([\s\S]*?)<\/script>/)[1].replace(/<%[\s\S]*?%>/g,'null');
function XHR(){this.open=()=>{};this.send=()=>{};this.setRequestHeader=()=>{};}
vm.runInNewContext(script,{document:{getElementById:get},XMLHttpRequest:XHR,setTimeout(){},setInterval(){},Date,HG633Changes:{handles:()=>true,submit:(url,fields)=>{submitted=fields;}}});
assert.equal(get('dns-primary').required,false);assert.equal(get('dns-primary6').required,true);
get('dns-form').onsubmit({preventDefault(){}});
assert.equal(submitted.transport,'ipv6');assert.equal(submitted.custom_primary6,'2606:4700:4700::1111');assert.equal(submitted.custom_primary,'');
get('dns-transport').value='auto';get('dns-transport').onchange();assert.equal(get('dns-primary').required,true);assert.equal(get('dns-primary6').required,false);
get('dns-provider').value='cloudflare';get('dns-provider').onchange();assert.match(get('dns-endpoint').textContent,/2606:4700:4700::1111/);
console.log('DOH_TRANSPORT_FORM_SERIALIZATION_AND_REQUIRED_FIELDS_PASSED');
