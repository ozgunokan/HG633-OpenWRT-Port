const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync(process.argv[2],'utf8');
for(const enabled of [true,false]){
 const nodes=new Map(),sent=[];
 function get(id){if(!nodes.has(id))nodes.set(id,{id,value:'',checked:true,children:[],get firstChild(){return this.children[0]},get options(){return this.children},appendChild(n){this.children.push(n)},removeChild(n){this.children.splice(this.children.indexOf(n),1)},addEventListener(){},querySelectorAll(){return[]}});return nodes.get(id)}
 get('wifi-country').value='PA';get('wl1_dfs_protection').checked=enabled;
 for(const dev of ['wl0','wl1'])for(const [key,value]of Object.entries({channel:dev==='wl0'?'6':'100',width:dev==='wl0'?'20':'80',encryption:'wpa2',cipher:'ccmp',ssid:'fixture',key:'fixture-password',power:'100',wep_auth:'open'}))get(dev+'_'+key).value=value;
 const catalog={PA:{wl0:[1,2,3,4,5,6,7,8,9,10,11],wl1:[36,40,44,48,100,104,108,112],wl1dfs:[36,40,44,48,100,104,108,112],supports5g:true,etsi:false}};
 const code=html.match(/<script>([\s\S]*?)<\/script>/)[1].replace(/var catalog=<%[\s\S]*?%>;/,'var catalog='+JSON.stringify(catalog)+';').replace(/<%[\s\S]*?%>/g,'null');
 function XHR(){this.open=()=>{};this.setRequestHeader=()=>{};this.send=data=>{if(data)sent.push(data)}}
 vm.runInNewContext(code,{document:{getElementById:get,createElement(){return{}}},XMLHttpRequest:XHR,setTimeout(){},HG633Changes:{handles(){return false}}});
 get('wifi-form').onsubmit({preventDefault(){}});
 const fields=new URLSearchParams(sent.at(-1));assert.equal(fields.get('wl1_dfs_protection'),enabled?'1':'0');assert.equal(fields.get('wl1_channel'),'100');assert.equal(fields.get('wl1_width'),'80');
}
console.log('WIFI_RADAR_CHECKBOX_SUBMITS_BOTH_ON_AND_OFF_WITH_100_80');
