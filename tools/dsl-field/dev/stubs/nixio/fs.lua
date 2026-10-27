local M={}
function M.readfile(p) local f=io.open(p,'rb');if not f then return nil end;local s=f:read('*a');f:close();return s end
function M.writefile(p,s) local f=io.open(p,'wb');if not f then return nil end;f:write(s);f:close();return true end
function M.access(p) local f=io.open(p,'rb');if f then f:close();return true end;return os.execute('test -e "'..p..'"')==0 end
function M.unlink(p) return os.remove(p) end
function M.rename(a,b) return os.rename(a,b) end
function M.chmod() return true end
function M.mkdir(p) return os.execute('mkdir "'..p..'" 2>/dev/null')==0 end
function M.dir() return function() end end
return M
