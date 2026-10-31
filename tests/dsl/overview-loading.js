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
