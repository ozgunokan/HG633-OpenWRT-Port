# LuCI page check: python3 luci-crawl.py HOST SYSAUTH_SID STOK OUT.json [MAXPAGES]
# Opens every admin page reachable from the menu in headless Chromium and records
# script errors, HTTP failures, stuck "Loading..." text and Lua errors. Resumable.
import sys,re,json,time,os
from playwright.sync_api import sync_playwright
host,sid,tok,out=sys.argv[1:5];maxpages=int(sys.argv[5]) if len(sys.argv)>5 else 200
base=f'http://{host}/cgi-bin/luci/;stok={tok}'
SKIP=re.compile(r'logout|\?|/hg633_[a-z_0-9]+$|/download|/reboot/|/realtime/[a-z]+_status|/realtime/bandwidth/.|/flash$|/action$')
st=json.load(open(out)) if os.path.exists(out) else {'res':{},'todo':['admin'],'seen':[]}
res,todo,seen=st['res'],st['todo'],set(st['seen'])
t0=time.time()
with sync_playwright() as p:
    b=p.chromium.launch();ctx=b.new_context(viewport={'width':1366,'height':900})
    ctx.add_cookies([{'name':'sysauth','value':sid,'domain':host.split(':')[0],'path':'/'}])
    while todo and time.time()-t0<140 and len(res)<maxpages:
        key=todo.pop(0)
        if key in seen:continue
        seen.add(key);pg=ctx.new_page();errs=[];bad=[]
        pg.on('console',lambda m:errs.append(m.text[:200]) if m.type=='error' else None)
        pg.on('pageerror',lambda e:errs.append('PAGEERROR '+str(e)[:200]))
        pg.on('response',lambda r:bad.append(f'{r.status} {r.url.split(";stok=")[-1][-70:]}') if r.status>=400 and 'favicon' not in r.url else None)
        pg.on('requestfailed',lambda r:bad.append('FAILED '+r.url.split(';stok=')[-1][-70:]))
        pg.on('dialog',lambda d:(errs.append('DIALOG '+d.message[:100]),d.dismiss()))
        text='';links=[]
        try:
            pg.goto(base+'/'+key,wait_until='load',timeout=25000);time.sleep(3)
            text=pg.inner_text('body');links=pg.eval_on_selector_all('a[href]','els=>els.map(e=>e.href)')
        except Exception as e: errs.append('GOTO '+str(e)[:150])
        loading=len(re.findall(r'Loading\.\.\.|Checking\.\.\.',text))
        server=[l[:150] for l in text.splitlines() if re.search(r'\.lua:\d+|Traceback|attempt to (call|index|compare|concatenate)|module .* not found|bad argument',l)][:3]
        res[key]={'errors':errs[:6],'http':sorted(set(bad))[:6],'loading':loading,'server':server,'len':len(text)}
        print(key,flush=True)
        for a in links:
            if ';stok=' in a and host in a:
                k=a.split(';stok=')[1].split('/',1)[1] if '/' in a.split(';stok=')[1] else ''
                k=k.split('#')[0]
                if k.startswith('admin') and not SKIP.search('/'+k) and k not in seen and k not in todo: todo.append(k)
        pg.close()
    b.close()
json.dump({'res':res,'todo':todo,'seen':sorted(seen)},open(out,'w'))
print('PAGES',len(res),'TODO',len(todo))
