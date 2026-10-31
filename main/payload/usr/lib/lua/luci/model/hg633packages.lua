module('luci.model.hg633packages',package.seeall)
local fs=require'nixio.fs'
local json=require'luci.model.hg633upgradejson'
local policy=json.decode(assert(fs.readfile('/usr/share/hg633-packages/policy.json'),'Package ownership policy missing'))
local byid={};for _,p in ipairs(policy.packages)do byid[p.id]=p end
function definition(id)return byid[id]end
function ids()local out={};for _,p in ipairs(policy.packages)do out[#out+1]=p.id end;return out end
function owner(path)
 for id,paths in pairs(policy.modules)do for _,p in ipairs(paths)do if path==p then return id end end end
 for _,r in ipairs(policy.rules)do if path:match(r.pattern)then return r.package end end
 return policy.default
end
function module_allowed(path,id)
 for _,p in ipairs(policy.modules[id] or {})do if path==p then return true end end
 return false
end
function requirements(id,requires)
 local d=assert(byid[id],'Unknown component');assert(type(requires)=='table','Missing component dependencies')
 for k,v in pairs(d.requires)do assert(requires[k]==v,'Required component ABI missing')end
 for k,v in pairs(requires)do assert(d.requires[k]==v,'Unexpected component dependency')end
 return true
end
function dependencies(id)
 local d=assert(byid[id],'Unknown component')
 for key,abi in pairs(d.requires)do
  local file=key=='hg633-core' and 'core-abi' or 'network-abi'
  local actual=(fs.readfile('/usr/share/hg633-packages/'..file) or ''):gsub('%s+$','')
  if actual~=abi then return false,'Update '..key..' first' end
 end
 return true
end
function executable(path)
 return path=='opt/zapret/nfq/nfqws' or path:match('^usr/libexec/hg633%-')~=nil or path:match('^usr/sbin/')~=nil or path:match('%.sh$')~=nil
end
