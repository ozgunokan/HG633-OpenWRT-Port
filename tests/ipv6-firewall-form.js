const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');const all=[];
function node(tag='div'){const n={tagName:tag.toUpperCase(),children:[],value:'',hidden:false,disabled:false,classList:{toggle(){}},appendChild(c){this.children.push(c);c.parentNode=this;return c;},setAttribute(){},scrollIntoView(){},focus(){},querySelectorAll(s){return this.children.flatMap(c=>[...(s==='input,select'&&['INPUT','SELECT'].includes(c.tagName)?[c]:[]),...c.querySelectorAll(s)]);}};all.push(n);return n;}
for(const m of html.matchAll(/id="([^"]+)"/g)){const n=node();n.id=m[1];}
function get(id){const n=all.find(n=>n.id===id);assert(n,id);return n;}
let data;const cfg={wan_ping:'1',wan_ping6:'0',redirects:[],rules:[]};
let script=html.match(/<script>([\s\S]*?)<\/script>/)[1];script=script.replace(/<%[\s\S]*?%>/,JSON.stringify(cfg)).replace(/<%[\s\S]*?%>/g,'null');
function XHR(){this.open=()=>{};this.send=()=>{};this.setRequestHeader=()=>{};}
vm.runInNewContext(script,{document:{getElementById:get,createElement:node,querySelectorAll(){return[];}},XMLHttpRequest:XHR,setInterval(){},HG633Changes:{handles(){return true;},submit(u,d){data=d;}}});
get('fw-add-rule').onclick();assert.equal(get('fw-field-family').value,'ipv4');get('fw-field-family').value='ipv6';get('fw-field-name').value='test';get('fw-field-direction').value='lan_wan';get('fw-field-direction').onchange();get('fw-field-source').value='2001:db8::1';get('fw-field-destination').value='2606:4700:4700::1111';get('fw-field-port').value='443';get('fw-editor-form').onsubmit({preventDefault(){}});
get('fw-wan-ping6').checked=true;get('fw-wan-ping6').onchange();get('fw-apply').onclick();const p=new URLSearchParams(data);assert.equal(p.get('r1_family'),'ipv6');assert.equal(p.get('wan_ping6'),'1');assert.equal(p.get('pf_count'),'0');assert.equal(p.get('r1_source'),'2001:db8::1');
console.log('IPV6_FIREWALL_FORM_SERIALIZATION_PASSED');
