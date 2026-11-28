module('luci.model.hg633theme',package.seeall)
local fs=require 'nixio.fs'
local app=require 'luci.model.hg633upgrade'
configdir='/etc/hg633/theme-config'
function defaults() return {mode='light'} end
function validate(c)
 if type(c)~='table' or (c.mode~='light' and c.mode~='dark' and c.mode~='auto') then return nil,'Choose Light, Dark or Automatic' end
 for k in pairs(c) do if k~='mode' then return nil,'Unknown theme setting' end end
 return true
end
function read()
 local c={mode=(fs.readfile(configdir..'/theme') or ''):match('^(%a+)\n?$')}
 return validate(c) and c or defaults()
end
function encode(c) assert(validate(c));return c.mode..'\n' end
function configure(c) assert(validate(c));app.mkdir(configdir);app.atomic(configdir..'/theme',encode(c));return read() end
-- Interface language. Pages are written in English; other languages are
-- applied in the browser by changes.js with i18n-<lang>.js (add-ons add
-- their own dictionaries).
langdir='/etc/hg633/lang-config'
languages={{code='en',name='English'},{code='tr',name='Türkçe'}}
local valid_lang={en=true,tr=true}
function lang_read()
 local v=(fs.readfile(langdir..'/lang') or ''):match('^(%a+)\n?$')
 return valid_lang[v] and v or 'en'
end
function lang_configure(v)
 assert(valid_lang[v],'Unknown language')
 app.mkdir(langdir);app.atomic(langdir..'/lang',v..'\n')
 return lang_read()
end
