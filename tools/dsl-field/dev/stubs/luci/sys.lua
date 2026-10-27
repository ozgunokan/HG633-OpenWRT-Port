return {exec=function(c) local f=io.popen(c);local s=f:read('*a');f:close();return s end,call=function(c) return os.execute(c) end}
