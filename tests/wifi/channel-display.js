const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');
function setup(){
 const nodes=new Map(),pending=[];
 function node(id=''){return {id,_value:'',get value(){return this._value;},set value(v){this._value=String(v);},checked:true,hidden:false,disabled:false,children:[],handlers:{},style:{},get options(){return this.children;},get firstChild(){return this.children[0];},appendChild(n){this.children.push(n);return n;},removeChild(n){this.children.splice(this.children.indexOf(n),1);},querySelectorAll(){return[];},addEventListener(kind,fn){this.handlers[kind]=fn;}};}
 function get(id){if(!nodes.has(id))nodes.set(id,node(id));return nodes.get(id);}
 get('wifi-country').value='PA';for(const dev of ['wl0','wl1'])for(const [key,value]of Object.entries({channel:dev==='wl0'?'6':'100',width:dev==='wl0'?'40':'80',encryption:'wpa2',cipher:'ccmp',ssid:'test',power:'100',wep_auth:'open'}))get(dev+'_'+key).value=value;
 const catalog={PA:{wl0:[1,2,3,4,5,6,7,8,9,10,11],wl1:[36,40,44,48,100,104,108,112],wl1dfs:[36,40,44,48,100,104,108,112],supports5g:true,etsi:false}};
 let code=html.match(/<script>([\s\S]*?)<\/script>/)[1].replace(/var catalog=<%[\s\S]*?%>;/,'var catalog='+JSON.stringify(catalog)+';').replace(/<%[\s\S]*?%>/g,'null');
 function XHR(){this.open=()=>{};this.send=()=>pending.push(this);}
 vm.runInNewContext(code,{document:{getElementById:get,createElement:()=>node()},XMLHttpRequest:XHR,setTimeout(){},HG633Changes:{handles(){return false;}}});
 return {get,update(state,pendingDraft=false,channel=36){const r=pending[0];r.status=200;r.responseText=JSON.stringify({state,pending:pendingDraft,runtime:{wl0:{up:true,channel:6,width:40},wl1:{up:true,channel,width:80}}});r.onload();}};
}
let s=setup();s.update('IDLE');assert.equal(s.get('wl1_channel').value,'36');
s.get('wl1_channel').value='100';s.get('wifi-form').handlers.change();s.update('IDLE',false,40);assert.equal(s.get('wl1_channel').value,'100');
s=setup();s.update('IDLE',true);assert.equal(s.get('wl1_channel').value,'100');
s=setup();s.update('APPLYING');assert.equal(s.get('wl1_channel').value,'100');
console.log('WIFI_LIVE_CHANNEL_SYNC_UNSAVED_EDIT_DRAFT_AND_TRANSACTION_PASSED');
