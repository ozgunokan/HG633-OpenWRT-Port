local records={}
package.loaded['nixio.fs']={readfile=function(p)return records[p] end}
package.loaded['luci.sys']={}
package.loaded['nixio']={}
package.loaded['luci.model.hg633lan']={}
assert(loadfile(arg[1]))()
local m=require'luci.model.hg633admin'
for _,case in ipairs({
 {passwd='root::0:0:root:/root:/bin/ash\n',empty=true},
 {passwd='root:x:0:0:root:/root:/bin/ash\n',shadow='root::1:0:99999:7:::\n',empty=true},
 {passwd='root:x:0:0:root:/root:/bin/ash\n',shadow='root:!:1:0:99999:7:::\n',empty=false},
 {passwd='root:!:0:0:root:/root:/bin/ash\n',empty=false},
 {passwd='root:$1$fixture$hash:0:0:root:/root:/bin/ash\n',empty=false},
 {passwd='root:x:0:0:root:/root:/bin/ash\n',empty=false},
 {passwd='',empty=false}
})do
 records['/etc/passwd']=case.passwd;records['/etc/shadow']=case.shadow
 assert(m.root_password_empty()==case.empty)
end
print('ROOT_EMPTY_PASSWORD_SHADOW_LOCKED_AND_MISSING_RECORDS_PASSED=7')
