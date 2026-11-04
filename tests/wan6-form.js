const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');const nodes=new Map([...html.matchAll(/id="([^"]+)"/g)].map(m=>[m[1],{value:'',hidden:false}]));let submitted,request;
const get=id=>{assert(nodes.has(id),id);return nodes.get(id);};
get('wan6-ipv6').value='1';get('wan6-ipv6_address').value='try';get('wan6-ipv6_pd').value='56';get('wan6-ipv6_dns_auto').value='0';get('wan6-ipv6_dns').value='2606:4700:4700::1111\n2001:4860:4860::8888';
class XHR{open(){}send(){request=this;}}
const script=[...html.matchAll(/<script[^>]*>([\s\S]*?)<\/script>/g)][0][1].replace(/<%[\s\S]*?%>/g,'null');
vm.runInNewContext(script,{document:{getElementById:get},XMLHttpRequest:XHR,setInterval(){},HG633Changes:{submit(url,data,cb){submitted=new URLSearchParams(data);cb({saved:true},200);}}});
assert.equal(get('wan6-custom-dns').hidden,false);get('wan6-form').onsubmit({preventDefault(){}});
assert.equal(submitted.get('ipv6'),'1');assert.equal(submitted.get('ipv6_pd'),'56');assert.equal(submitted.get('ipv6_dns'),'2606:4700:4700::1111\n2001:4860:4860::8888');
assert.equal(submitted.has('password'),false);assert.equal(submitted.has('protocol'),false);
get('wan6-ipv6_dns_auto').value='1';get('wan6-ipv6_dns_auto').onchange();assert.equal(get('wan6-custom-dns').hidden,true);
request.status=200;request.responseText=JSON.stringify({ipv6:{state:'ROUTED',addresses:[{text:'2001:db8::123/64'}],delegated_prefixes:[{text:'2001:db8:100::/56'}],lan:{prefix:'2001:db8:100::/64'},upstream_dns:['2606:4700:4700::1111']}});request.onload();
assert.equal(get('wan6-address').textContent,'2001:db8::123/64');assert.equal(get('wan6-prefix').textContent,'2001:db8:100::/56');
console.log('WAN6_FORM_DNS_PREFIX_AND_SHARED_TRANSACTION_PASSED');
