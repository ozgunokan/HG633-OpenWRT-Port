#!/usr/bin/lua
-- HG633 add-on hg633-usb-storage: LAN share pages (copied to the share
-- server's /tmp document root as /cgi-bin/share). Lists folders, sends files
-- and, when allowed in the panel, stores uploads without holding them in RAM.
local fs=require'nixio.fs'
local m=require'luci.model.hg633usbstorage'
local out=io.stdout

local function esc(s) return (tostring(s):gsub('[&<>"\']',function(c) return ({['&']='&amp;',['<']='&lt;',['>']='&gt;',['"']='&quot;',["'"]='&#39;'})[c] end)) end
local function urlenc(s) return (s:gsub('[^%w%-%._~/]',function(c) return string.format('%%%02X',c:byte()) end)) end
local function urldec(s) return (s:gsub('%%(%x%x)',function(h) return string.char(tonumber(h,16)) end)) end
local function page(status,title,body)
 out:write('Status: ',status,'\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\n\r\n')
 out:write('<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>',esc(title),'</title><style>',
  'body{font:14px/1.45 system-ui,sans-serif;background:#f4f6f8;color:#16202a;margin:0;padding:18px}main{max-width:900px;margin:auto;background:#fff;border:1px solid #cdd7e0;border-radius:4px;padding:18px}',
  'h1{font-size:18px;margin:0 0 4px}p{margin:4px 0 12px;color:#5b6b7a}a{color:#008c87;text-decoration:none}a:hover{text-decoration:underline}',
  'table{width:100%;border-collapse:collapse}td,th{padding:7px 6px;border-bottom:1px solid #e6ebf0;text-align:left}td.n,th.n{text-align:right;white-space:nowrap;color:#5b6b7a}',
  'form{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin:0 0 14px;padding:10px;border:1px solid #cdd7e0;border-radius:4px}',
  'button{background:#008c87;color:#fff;border:0;border-radius:4px;padding:8px 16px;font-weight:600;cursor:pointer}.err{color:#b42318}',
  '</style></head><body><main>',body,'</main></body></html>')
end
local function fail(status,msg) page(status,'HG633 USB','<h1>HG633 USB</h1><p class="err">'..esc(msg)..'</p><p><a href="/cgi-bin/share/">Files</a></p>') end

local s=m.settings()
if s.enabled~='1' then return fail('403 Forbidden','The share is turned off.') end
local root=m.share_root(s)
if not m.volume(m.MAIN) or m.kind(root)~='dir' then return fail('503 Service Unavailable','No USB disk is connected, or the shared folder does not exist.') end

local rel=urldec(os.getenv('PATH_INFO') or ''):gsub('^/+',''):gsub('/+$','')
local full,clean=m.resolve(root,rel)
if not full then return fail('404 Not Found','Not found.') end
local st=fs.lstat(full)
local base='/cgi-bin/share/'..(clean=='' and '' or urlenc(clean)..'/')

local function upload()
 if s.upload~='1' then return fail('403 Forbidden','Uploading is turned off.') end
 if st.type~='dir' then return fail('400 Bad Request','Upload into a folder.') end
 -- Refuse uploads posted from other web sites: the form carries a key that
 -- only pages of this server show (uhttpd passes no Origin header to CGI).
 local key=(fs.readfile(m.RUN..'/share.key') or ''):match('^(%x+)')
 local origin=(os.getenv('HTTP_REFERER') or ''):match('^(https?://[^/]+)')
 if not key or (os.getenv('QUERY_STRING') or ''):match('k=(%x+)')~=key or (origin and origin~='http://'..(os.getenv('HTTP_HOST') or '')) then
  return fail('403 Forbidden','Upload refused: it did not come from this page. Reload the page and try again.')
 end
 local len=tonumber(os.getenv('CONTENT_LENGTH') or '')
 local b=(os.getenv('CONTENT_TYPE') or ''):match('boundary="?([^";]+)"?')
 if not len or len<1 or not b then return fail('400 Bad Request','Invalid upload.') end
 if len+1048576>m.free_bytes(full) then return fail('507 Insufficient Storage','Not enough free space on the USB disk.') end
 local remaining,buf=len,''
 local function more() if remaining<=0 then return false end;local c=io.read(math.min(65536,remaining));if not c or #c==0 then remaining=0;return false end;remaining=remaining-#c;buf=buf..c;return true end
 local hend
 repeat hend=buf:find('\r\n\r\n',1,true) until hend or #buf>16384 or not more()
 if not hend then return fail('400 Bad Request','Invalid upload.') end
 local head=buf:sub(1,hend-1);buf=buf:sub(hend+4)
 if not head:find('name="file"',1,true) then return fail('400 Bad Request','Invalid upload.') end
 local name=m.clean_upload_name(head:match('filename="([^"]*)"'))
 if not name then return fail('400 Bad Request','Invalid file name.') end
 local tmp=full..'/'..m.TMP_PREFIX..require('luci.sys').uniqueid(8)
 local f=io.open(tmp,'wb');if not f then return fail('500 Internal Server Error','Could not write to the USB disk.') end
 local delim='\r\n--'..b;local done,ok=false,true
 while true do
  local i=buf:find(delim,1,true)
  if i then ok=f:write(buf:sub(1,i-1)) and ok;done=true;break end
  if #buf>#delim then ok=f:write(buf:sub(1,#buf-#delim)) and ok;buf=buf:sub(#buf-#delim+1) end
  if not ok or not more() then break end
 end
 ok=f:close() and ok
 while remaining>0 and io.read(math.min(65536,remaining)) do remaining=remaining-65536 end
 if not done or not ok then fs.unlink(tmp);return fail('500 Internal Server Error','The upload did not complete.') end
 local final=m.unique(full,name)
 if not final or not fs.rename(tmp,full..'/'..final) then fs.unlink(tmp);return fail('500 Internal Server Error','Could not save the file.') end
 out:write('Status: 303 See Other\r\nLocation: ',base,'\r\nContent-Length: 0\r\n\r\n')
end

local TYPES={jpg='image/jpeg',jpeg='image/jpeg',png='image/png',gif='image/gif',webp='image/webp',mp4='video/mp4',mkv='video/x-matroska',webm='video/webm',
 mp3='audio/mpeg',m4a='audio/mp4',flac='audio/flac',ogg='audio/ogg',wav='audio/wav',pdf='application/pdf',txt='text/plain; charset=utf-8',log='text/plain; charset=utf-8'}
local function send()
 local ext=(full:match('%.([%w]+)$') or ''):lower();local t=TYPES[ext]
 local fh=io.open(full,'rb');if not fh then return fail('404 Not Found','Not found.') end
 local name=full:match('[^/]+$')
 out:write('Status: 200 OK\r\nContent-Type: ',t or 'application/octet-stream','\r\nContent-Length: ',string.format('%.0f',st.size),'\r\nX-Content-Type-Options: nosniff\r\n',
  'Content-Disposition: ',t and 'inline' or 'attachment',"; filename*=UTF-8''",urlenc(name):gsub('/','%%2F'),'\r\n\r\n')
 if os.getenv('REQUEST_METHOD')=='HEAD' then fh:close();return end
 while true do local c=fh:read(65536);if not c then break end;if not out:write(c) then break end end
 fh:close()
end

local function listing()
 if not (os.getenv('REQUEST_URI') or ''):match('^[^?]*/$') then
  out:write('Status: 301 Moved Permanently\r\nLocation: ',base,'\r\nContent-Length: 0\r\n\r\n');return
 end
 local rows,more=m.list(full)
 local h={'<h1>HG633 USB</h1><p>/',esc(clean),'</p>'}
 local key=(fs.readfile(m.RUN..'/share.key') or ''):match('^(%x+)')
 if s.upload=='1' and key then h[#h+1]='<form method="post" enctype="multipart/form-data" action="'..esc(base..'?k='..key)..'"><input type="file" name="file" required><button type="submit">Upload</button></form>' end
 h[#h+1]='<table><tr><th>Name</th><th class="n">Size</th><th class="n">Modified</th></tr>'
 if clean~='' then h[#h+1]='<tr><td><a href="../">..</a></td><td></td><td></td></tr>' end
 for _,r in ipairs(rows) do
  local href=urlenc(r.name)..(r.dir and '/' or '')
  h[#h+1]='<tr><td><a href="'..esc(href)..'">'..esc(r.name)..(r.dir and '/' or '')..'</a></td><td class="n">'..(r.dir and '' or m.human(r.size))..'</td><td class="n">'..os.date('%Y-%m-%d %H:%M',r.mtime)..'</td></tr>'
 end
 if #rows==0 then h[#h+1]='<tr><td colspan="3">Empty folder.</td></tr>' end
 h[#h+1]='</table>'
 if more then h[#h+1]='<p>Only the first 2000 items are shown.</p>' end
 page('200 OK','HG633 USB',table.concat(h))
end

local method=os.getenv('REQUEST_METHOD') or 'GET'
if method=='POST' then upload()
elseif method~='GET' and method~='HEAD' then fail('405 Method Not Allowed','Not allowed.')
elseif st.type=='dir' then listing()
else send() end
