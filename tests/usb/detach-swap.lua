-- Decision test for ctx.detach in hg633-usb (stubs only, no mounts): lua detach-swap.lua [usr/sbin/hg633-usb]
local s=io.open(arg[1] or '/usr/sbin/hg633-usb'):read('*a');local a=s:find('ctx.detach=function',1,true);local b=s:find('\nend\n',a,true)
local function run(used,off) local calls={}
 local env={ctx={},root='/tmp/x',read=function() return 'Filename Type Size Used Priority\n/mnt/hg633-usb/.hg633-swap file 131064 '..used..' -1\n/mnt/hg633-usb2/s file 9 9 -1\n' end,q=function(x) return x end,log=function() end,fs={access=function() return true end},sys={call=function(c) calls[#calls+1]=c;return c:match('^swapoff') and off or c:match('^umount /') and 1 or 0 end},tostring=tostring}
 local f=assert(loadstring(s:sub(a,b+4)));setfenv(f,env);f();return env.ctx.detach('/mnt/hg633-usb'),calls end
local r,c=run(12,0);assert(r==false and #c==0,'used swap: mount kept')
r,c=run(0,1);assert(r==false and #c==1,'swapoff failed: mount kept')
r,c=run(0,0);assert(r==true and #c==4 and c[1]:match('^swapoff') and c[3]:match('^umount %-l') and c[4]:match('swapwait'),'order')
print('USB_DETACH_SWAP_OK')
