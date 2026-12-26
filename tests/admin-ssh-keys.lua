-- SSH public key validation of the Administration page. Run on the modem or in
-- an ARM root with nixio: lua tests/admin-ssh-keys.lua <hg633admin.lua> <keys>
-- <keys>: ssh-keygen output lines, first Ed25519, then RSA, then ECDSA.
local source=assert(arg[1]);local k={}
for line in assert(io.open(assert(arg[2]))):lines() do k[#k+1]=line end
dofile(source);local m=package.loaded['luci.model.hg633admin'] or _G
local v=m.validatekeys;local n=0
local function ok(value,want,name) assert(value==want,name);n=n+1 end
local function bad(text,name) local a,why=v(text);assert(a==nil and type(why)=='string',name);n=n+1 end
local ed,rsa=k[1],k[2];local b=ed:match('^%S+ (%S+)')
ok(v(''),0,'empty');ok(v(ed),1,'ed25519');ok(v(rsa),1,'rsa');ok(v(ed..'\r\n# note\n\n'..rsa..'\n'),2,'both')
ok(v('ssh-ed25519 '..b),1,'no comment')
bad(k[3],'ecdsa');bad('nonsense','no type');bad('ssh-dss '..b,'dss')
bad(ed..'\n'..ed,'duplicate');bad('ssh-rsa '..b,'type mismatch');bad('ssh-ed25519 '..rsa:match('^%S+ (%S+)'),'type mismatch 2')
bad('ssh-ed25519 '..b:sub(1,-5),'short');bad('ssh-ed25519 '..b..'AAAA','trailing data');bad('command="x" '..ed,'options')
print('ADMIN_SSH_KEY_CHECKS_PASSED='..n)
