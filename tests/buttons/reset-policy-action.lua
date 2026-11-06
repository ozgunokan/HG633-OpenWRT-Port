local base=assert(arg[1]);local p=assert(loadfile(base..'/hg633button.lua'))();local action=assert(loadfile(base..'/hg633buttonaction.lua'))();local count=0
local function check(v,msg)assert(v,msg);count=count+1 end
local function feed(s,level,t)local e,h=p.sample(s,level,t);return e,h end
local function armed()local s=p.new();feed(s,1,0);feed(s,1,.2);feed(s,1,1.3);return s end
local function press(s,start,duration)
 feed(s,0,start);feed(s,0,start+.2)
 local ready=feed(s,0,start+duration-.01)
 feed(s,1,start+duration);local e,h=feed(s,1,start+duration+.2);return e,h,ready
end
local s=armed();check(s.armed,'high stable arms')
local e,h=press(s,2,1.1);check(e=='REBOOT' and math.abs(h-1.1)<.001,'short release reboots')
check(not feed(s,1,4),'no repeat action')
local s=armed();local e,h,ready=press(s,2,11);check(ready=='RESET_READY' and e=='RESET' and h==11,'long hold then release resets')
local s=armed();local e,h=press(s,2,.2);check(e=='IGNORED','short noise ignored')
local s=p.new();feed(s,0,0);feed(s,0,.2);feed(s,0,15);feed(s,1,16);check(not feed(s,1,16.2),'button held at boot does not reset')
feed(s,1,17.3);check(s.armed,'release after boot arms')
local s=armed();feed(s,0,2);feed(s,0,2.2);check(feed(s,0,13)=='RESET_READY','threshold gives readiness only');check(feed(s,0,15)==nil,'held button never executes action')
check(feed(s,0,33)=='HOLD_CANCELLED','stuck button cancels');feed(s,1,34);check(not feed(s,1,34.2),'stuck release does not reset')
local s=armed();feed(s,0,2);feed(s,0,2.2);check(feed(s,nil,3)=='INPUT_UNAVAILABLE','invalid read fails closed');feed(s,1,14);check(not feed(s,1,14.2),'invalid read cancels hold')
local s=armed();feed(s,0,2);feed(s,1,2.05);feed(s,1,2.3);check(not s.press,'bounce does not start hold')
local function ctx(options)
 options=options or {};local calls={};local c={}
 for _,k in ipairs({'backup','confirm','queue','reboot','unlock','cancel'})do local name=k;c[name]=function(v)calls[#calls+1]={name,v};if options.fail==name then error('fixture failure')end end end
 c.lock=function()calls[#calls+1]={'lock'};return not options.busy end
 c.prepare=function()calls[#calls+1]={'prepare'};if options.fail=='prepare'then error('fixture failure')end;return {id='owned-journal'}end
 return c,calls
end
local c,cs=ctx();check(action.run('RESET',c),'reset action succeeds');check(#cs==3 and cs[2][1]=='prepare' and cs[3][1]=='queue','clean reset stages intent then reboots; no backup or old settings journal')
local c,cs=ctx();action.run('REBOOT',c);check(#cs==2 and cs[2][1]=='reboot','short press never stages defaults')
local c,cs=ctx({busy=true});check(not pcall(action.run,'RESET',c) and #cs==1,'busy transaction untouched')
local c,cs=ctx({fail='prepare'});check(not pcall(action.run,'RESET',c) and cs[#cs][1]=='unlock' and #cs==3,'invalid defaults prevent reset staging')
local c,cs=ctx({fail='queue'});check(not pcall(action.run,'RESET',c) and cs[#cs-1][1]=='cancel' and cs[#cs][1]=='unlock','failure cancels prepared defaults and unlocks')
local c,cs=ctx();check(not pcall(action.run,'unknown',c) and #cs==0,'unknown action refused')
print('RESET_BUTTON_POLICY_ACTION_OK '..count..' checks; no real reset or reboot')
