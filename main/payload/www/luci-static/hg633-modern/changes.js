/* HG633 interface translation. Pages are written in English; when the
 * router language is not English, visible text is looked up in dictionaries
 * keyed by the English text (exact strings, then patterns) and replaced in
 * place, including text added later by page scripts. Add-ons register their
 * own entries with HG633I18n.add(). User data (inputs, logs, code) is left
 * alone. */
(function () {
  'use strict';
  var lang = window.HG633_LANG || 'en';
  var exact = {}, patterns = [], missing = {}, collect = /[?&]i18n-collect=1/.test(location.search);
  var SKIP = { SCRIPT: 1, STYLE: 1, TEXTAREA: 1, CODE: 1, PRE: 1, KBD: 1, SAMP: 1, NOSCRIPT: 1 };
  var ATTRS = ['placeholder', 'title', 'aria-label', 'alt'];

  function norm(s) { return s.replace(/\s+/g, ' ').trim(); }
  function lookup(s) {
    var key = norm(s);
    if (!key || !/[A-Za-z]/.test(key)) return null;
    if (Object.prototype.hasOwnProperty.call(exact, key)) return exact[key];
    for (var i = 0; i < patterns.length; i++) {
      var p = patterns[i], m = key.match(p[0]);
      if (m) return p[1].replace(/\$(t?)(\d)/g, function (_, t, n) {
        var g = m[+n] || '';
        if (!t) return g;
        var r = lookup(g);
        return r === null ? g : r;
      });
    }
    if (collect) missing[key] = 1;
    return null;
  }
  function translate(s) {
    var t = lookup(s);
    if (t === null) return s;
    var lead = s.match(/^\s*/)[0], trail = s.match(/\s*$/)[0];
    return lead + t + trail;
  }
  // data-i18n-lines marks a log (normally skipped) whose lines are
  // translated one by one.
  function lined(el) { return el && el.nodeType === 1 && el.hasAttribute('data-i18n-lines'); }
  function skipped(el) {
    for (var e = el; e && e.nodeType === 1; e = e.parentNode) {
      if (lined(e)) return false;
      if (SKIP[e.tagName] || e.isContentEditable || (e.hasAttribute && e.hasAttribute('data-no-i18n'))) return true;
    }
    return false;
  }
  function doText(node) {
    if (!node.parentNode || skipped(node.parentNode)) return;
    var v = node.nodeValue, t;
    if (lined(node.parentNode)) t = v.split('\n').map(translate).join('\n');
    else t = translate(v);
    if (t !== v) node.nodeValue = t;
  }
  function doElement(el) {
    if (skipped(el)) return;
    for (var i = 0; i < ATTRS.length; i++) {
      var a = el.getAttribute(ATTRS[i]);
      if (a) { var t = translate(a); if (t !== a) el.setAttribute(ATTRS[i], t); }
    }
    if (el.tagName === 'INPUT' && /^(button|submit|reset)$/i.test(el.type) && el.value) {
      var tv = translate(el.value); if (tv !== el.value) el.value = tv;
    }
  }
  function walk(root) {
    if (!root) return;
    if (root.nodeType === 3) { doText(root); return; }
    if (root.nodeType !== 1 && root.nodeType !== 9 && root.nodeType !== 11) return;
    if (root.nodeType === 1) { if (skipped(root)) return; doElement(root); }
    var w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT, null, false), n;
    while ((n = w.nextNode())) {
      if (n.nodeType === 3) doText(n); else doElement(n);
    }
  }
  var started = false;
  function add(dict) {
    if (!dict) return;
    var src = dict[lang];
    if (!src) return;
    for (var k in src.exact || {}) if (Object.prototype.hasOwnProperty.call(src.exact, k)) exact[norm(k)] = src.exact[k];
    (src.patterns || []).forEach(function (p) { patterns.push([new RegExp('^' + p[0] + '$'), p[1]]); });
    if (started) walk(document.body); else activate();
  }
  window.HG633I18n = {
    lang: lang, add: add, t: function (s) { return translate(s); },
    missing: function () { return Object.keys(missing).sort(); }
  };
  var busy = false;
  var obs = new MutationObserver(function (list) {
    if (busy) return; busy = true;
    try {
      list.forEach(function (m) {
        if (m.type === 'characterData') doText(m.target);
        else if (m.type === 'attributes') { if (m.target.nodeType === 1) doElement(m.target); }
        else for (var i = 0; i < m.addedNodes.length; i++) walk(m.addedNodes[i]);
      });
    } finally { busy = false; }
  });
  function start() {
    if (started) return;
    started = true;
    document.title = translate(document.title);
    walk(document.body);
    obs.observe(document.body, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ATTRS.concat(['value']) });
  }
  // English pages need no work unless a Turkish-source add-on registers an
  // English dictionary; other languages always translate.
  var activated = false;
  function activate() {
    if (activated) return;
    activated = true;
    var na = window.alert, nc = window.confirm, np = window.prompt;
    window.alert = function (m) { return na.call(window, translate(String(m))); };
    window.confirm = function (m) { return nc.call(window, translate(String(m))); };
    window.prompt = function (m, d) { return np.call(window, translate(String(m)), d); };
    if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start); else start();
  }
  if (lang !== 'en') activate();
})();

(function () {
 'use strict';
 var api = window.HG633Changes = {}, base, token, active = false, saveOnly = false, items = [], overlay, notice, list, toggle;
 var specs = {snr:['hg633_snr_apply','hg633_snr_status','hg633_snr_confirm'],admin:['hg633_admin_apply','hg633_admin_status','hg633_admin_confirm'],wan:['hg633_wan_apply','hg633_wan_status','hg633_wan_confirm'],lan:['hg633_lan_apply','hg633_lan_status','hg633_lan_confirm'],wifi:['hg633_wifi_apply','hg633_wifi_status','hg633_wifi_confirm'],firewall:['hg633_firewall_apply','hg633_firewall_status','hg633_firewall_confirm'],doh:['hg633_doh_apply','hg633_doh_status','hg633_doh_confirm'],sqm:['hg633_sqm_apply'],zapret:['hg633_zapret_apply'],time:['hg633_time_apply'],system:['hg633_time_apply'],theme:['hg633_theme_apply'],offload:['hg633_offload_policy']};
 function encode(fields) { return Object.keys(fields).map(function(k){return encodeURIComponent(k)+'='+encodeURIComponent(fields[k]);}).join('&'); }
 function fields(data) { if(typeof data !== 'string') return data; var out={};data.split('&').forEach(function(p){var i=p.indexOf('=');if(i>=0)out[decodeURIComponent(p.slice(0,i).replace(/\+/g,' '))]=decodeURIComponent(p.slice(i+1).replace(/\+/g,' '));});return out; }
 function endpoint(url) { return url.split('/').pop().split('?')[0]; }
 function kind(url,data) { var e=endpoint(url);if(e==='hg633_admin_apply')return data.action==='ssh'?'admin':null;if(e==='hg633_time_apply')return data.action==='system'?'system':data.action==='save'?'time':null;return Object.keys(specs).filter(function(k){return specs[k][0]===e;})[0]; }
 function request(path,data,cb) {
  var x=new XMLHttpRequest(),done=false;x.open(data===null?'GET':'POST',base+'/'+path,true);x.timeout=45000;
  if(data!==null){data=Object.assign({},data,{token:token});x.setRequestHeader('Content-Type','application/x-www-form-urlencoded');}
  function finish(){if(done)return;done=true;var s;try{s=JSON.parse(x.responseText);}catch(e){}cb(s,x.status);}
  x.onload=x.onerror=x.ontimeout=finish;x.send(data===null?null:encode(data));
 }
 function text(s) { if(notice)notice.textContent=s; }
 // A section that needs the user's own check (DSL bridge SNR) waits with
 // Keep / Revert buttons; the router restores the old value on timeout.
 function decide(show,path,id) {
  ['keep','revert'].forEach(function(a){var b=document.getElementById('hg633-changes-'+a);if(!b)return;b.hidden=!show;b.disabled=false;
   b.onclick=show?function(){document.getElementById('hg633-changes-keep').disabled=document.getElementById('hg633-changes-revert').disabled=true;text(a==='keep'?'Keeping the new setting...':'Restoring the previous setting...');request(path,{id:id,action:a},function(){});}:null;});
 }
 function sectionLabel(kind) { return {admin:'SSH access',wan:'WAN / WAN6',snr:'DSL training margin',lan:'LAN and DHCP',wifi:'Wi-Fi',firewall:'firewall',doh:'DNS',sqm:'SQM',zapret:'Zapret',time:'time and NTP',system:'system settings',theme:'theme',offload:'acceleration'}[kind]||'settings'; }
 function fieldLabel(key) {
  var names={target:'Target margin',bridge_mgmt:'Management access from LAN4',bridge_mgmt_vid:'Management VLAN ID',ipv6:'IPv6 connection',ipv6_address:'IPv6 address request',ipv6_pd:'Delegated prefix request',ipv6_dns_auto:'IPv6 DNS source',ipv6_dns:'IPv6 DNS servers',enabled:'Enabled',hostname:'Hostname',description:'Description',notes:'Notes',zone:'Time zone',servers:'NTP servers',mode:'Mode',ip:'IPv4 address',netmask:'Netmask',gateway:'Gateway',dns:'DNS servers',vlan:'Uplink VLAN ID',protocol:'Protocol',uplink:'WAN connection',bridge_port:'Bridge output port',bridge_tagged:'Bridge output tagging',bridge_vid:'Bridge output VLAN ID',username:'PPPoE username',password:'PPPoE password',service:'PPPoE service',mtu:'MTU',dhcp:'DHCP server',start:'DHCP range start',stop:'DHCP range end',lease:'Lease time',hosts:'Static leases',ssid:'Network name',key:'Wi-Fi password',country:'Country',power:'Transmit power',encryption:'Security',cipher:'Cipher',channel:'Channel',width:'Channel width',dfs:'DFS channels',download:'Download limit',upload:'Upload limit',qdisc:'Queue discipline',script:'Queue setup',strategy:'Strategy',provider:'DNS provider',transport:'DoH HTTPS transport',custom_primary6:'Primary resolver IPv6',custom_secondary6:'Secondary resolver IPv6',redirect:'DNS redirect',wan_ping:'WAN IPv4 ping',wan_ping6:'WAN IPv6 ping',family:'IP family',family:'IP family',port:'Port',interface:'Interface',keepalive:'Keepalive',password_auth:'Password login',root_login:'Root login',forwarding:'SSH forwarding',idle:'Idle timeout'};
  var parts=key.split('.'),prefix='';if(parts[0]==='wl0'||parts[0]==='wl1')prefix=(parts.shift()==='wl0'?'2.4 GHz: ':'5 GHz: ');else if(parts[0]==='rules'||parts[0]==='redirects')prefix=(parts.shift()==='rules'?'Traffic rule ':'Port forward ')+parts.shift()+': ';
  return prefix+(names[parts.join('.')]||parts.join(' ').replace(/_/g,' '));
 }
 function show() {overlay.hidden=false;document.getElementById('hg633-changes-close').focus();}
 function render(s) {
  if(!s||!s.items)return;items=Array.isArray(s.items)?s.items:[];toggle.textContent='Unsaved changes ('+s.count+')';toggle.hidden=s.count===0&&!active;
  list.textContent='';items.forEach(function(i){var row=document.createElement('li'),title=document.createElement('strong'),detail=document.createElement('span');title.textContent=i.label;detail.textContent=i.changed.map(fieldLabel).join(', ');row.appendChild(title);row.appendChild(detail);list.appendChild(row);});
  if(!items.length&&!active)text('No pending changes.');
  document.getElementById('hg633-changes-apply').disabled=active||!items.length;
  document.getElementById('hg633-changes-discard').disabled=active||!items.length;
 }
 api.refresh=function(){if(!base)return;request('hg633_changes_status',null,function(s,c){if(c===200)render(s);});};
 api.handles=function(url,data){return !!kind(url,fields(data));};
 api.stage=function(url,data,cb){data=Object.assign({},fields(data),{save_only:'1'});request(endpoint(url),data,function(s,c){api.refresh();cb(s,c);});};
 api.submit=function(url,data,cb){
  var only=saveOnly;saveOnly=false;
  api.stage(url,data,function(s,c){if(c!==200||!s||!s.saved){cb(s,c);return;}if(only){text('Changes saved. Use Save & Apply to activate them.');cb(s,c);}else api.apply(function(ok,error){cb(ok?{applied:true,state:'COMMITTED'}:{error:error},ok?200:409);});});
 };
 api.apply=function(done){
  if(active){if(done)done(false,'An apply is already running.');return;}
  active=true;show();text('Applying saved changes...');render({items:items,count:items.length});
  function finish(ok,error){decide(false);error=String(error||'').replace(/\/[\w.\/-]+\.lua:\d+:\s*/g,'');request('hg633_changes_action',{action:'finish'},function(){active=false;api.refresh();text(ok?'All changes applied.':error+' Pending changes were kept; completed sections stay applied.');if(done)done(ok,error);if(ok)setTimeout(function(){var h=window.location.href,i=h.replace(/\/admin\/network\/network\/wan6?(?=[?#]|$)/,'/admin/network/network');if(i!==h)window.location.href=i;else window.location.reload();},1000);});}
  function next(){request('hg633_changes_action',{action:'next'},function(d,c){
   if(c!==200||!d){finish(false,d&&d.error||'Connection lost. Reconnect and retry Save & Apply.');return;}
   if(d.complete){finish(true);return;}
   var spec=specs[d.kind];if(!spec){finish(false,'Unsupported settings section.');return;}
   text('Applying '+sectionLabel(d.kind)+'...');
   request(spec[0],d.fields,function(s,code){
    if(code!==200||!s){finish(false,s&&s.error||'Connection interrupted. Reconnect to the router and retry.');return;}
    function ack(){request('hg633_changes_action',{action:'ack',kind:d.kind,version:d.version},function(a,ac){if(ac!==200){finish(false,a&&a.error||'Could not acknowledge settings.');return;}api.refresh();next();});}
    if(!spec[1]){ack();return;}
    var id=s.id,deadline=Date.now()+900000;
    function poll(){request(spec[1],null,function(status,sc){
     if(Date.now()>deadline){finish(false,'Apply timed out; inspect runtime status before retrying.');return;}
     if(sc!==200||!status||status.id!==id){text('Reconnecting to the router... Keep this window open.');setTimeout(poll,2000);return;}
     var state=status.transaction||status.state;
     if(state==='AWAITING_USER'){
      var keep=document.getElementById('hg633-changes-keep');if(keep&&keep.hidden)decide(true,spec[2],id);
      if(!keep||!keep.disabled)text(status.remaining+' seconds left. Verify Internet on the downstream router, then keep these settings.');setTimeout(poll,1000);return;
     }
     decide(false);
     if(state==='COMMITTED'){ack();return;}
     if(['ROLLED_BACK','FAILED_ROLLED_BACK','RECOVERY_FAILED'].indexOf(state)>=0){finish(false,'Could not apply '+sectionLabel(d.kind)+': '+(status.error||state)+'.');return;}
     if(state==='AWAITING_CONFIRMATION'){
      text('Router reachable again; confirming the new '+sectionLabel(d.kind)+' settings...');request(spec[2],{id:id},function(r,rc){if(rc!==200){text('Waiting for the router...');}setTimeout(poll,1000);});
     }else{ text(state==='DFS_CAC'?'Wi-Fi is listening for radar. Keep this window open.':'Applying '+sectionLabel(d.kind)+'...');setTimeout(poll,1500); }
    });}poll();
   });
  });}
  request('hg633_changes_action',{action:'begin'},function(s,c){if(c!==200){active=false;api.refresh();text(s&&s.error||'Could not start apply.');if(done)done(false,s&&s.error||'Could not start apply.');return;}next();});
 };
 api.init=function(config){
  base=config.base;token=config.token;
  toggle=document.getElementById('hg633-changes-toggle');overlay=document.getElementById('hg633-changes-dialog');notice=document.getElementById('hg633-changes-notice');list=document.getElementById('hg633-changes-list');
  toggle.onclick=show;document.getElementById('hg633-changes-close').onclick=function(){overlay.hidden=true;toggle.focus();};
  document.getElementById('hg633-changes-apply').onclick=function(){api.apply();};
  document.getElementById('hg633-changes-discard').onclick=function(){request('hg633_changes_action',{action:'discard',kind:'all'},function(s,c){if(c===200)window.location.reload();else text(s&&s.error||'Could not discard changes.');});};
  document.addEventListener('click',function(e){var b=e.target.closest&&e.target.closest('button');if(b&&b.type==='submit')saveOnly=b.getAttribute('data-save-only')==='1';},true);
  document.addEventListener('keydown',function(e){if(e.key==='Escape'&&!overlay.hidden){overlay.hidden=true;toggle.focus();}});
  document.addEventListener('submit',function(e){if(e.submitter)saveOnly=e.submitter.getAttribute('data-save-only')==='1';},true);
  document.addEventListener('DOMContentLoaded',function(){
   document.querySelectorAll('[data-pending-apply]').forEach(function(b){
    if(b.parentNode.classList.contains('hg633-settings-buttons'))return;
    var parent=b.parentNode,group=document.createElement('div'),save=document.createElement('button');
    group.className='hg633-settings-buttons';group.setAttribute('role','group');group.setAttribute('aria-label','Settings actions');
    save.type=b.type==='submit'?'submit':'button';save.textContent='Save';save.className='hg633-save-only';save.setAttribute('data-save-only','1');
    save.onclick=function(){saveOnly=true;if(b.type!=='submit')b.click();};
    parent.insertBefore(group,b);group.appendChild(save);group.appendChild(b);b.textContent='Save & Apply';
    while(group.nextElementSibling&&group.nextElementSibling.tagName==='BUTTON'&&!group.nextElementSibling.hasAttribute('data-pending-apply'))group.appendChild(group.nextElementSibling);
   });
   api.refresh();setInterval(api.refresh,5000);
  });
 };
})();
