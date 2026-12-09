-- Device test for the hg633-usb-storage helpers (needs nixio: run on the router).
-- lua usb-storage-paths.lua /usr/lib/lua/luci/model/hg633usbstorage.lua
local fs=require'nixio.fs'
dofile(arg[1] or '/usr/lib/lua/luci/model/hg633usbstorage.lua')
local m=assert(package.loaded['luci.model.hg633usbstorage'])
local n=0
local function check(v,msg) assert(v,msg);n=n+1 end
local u='T\195\188rk\195\167e \197\159.pdf'
check(m.name_ok('a.txt') and m.name_ok(u) and m.name_ok('with space'),'plain and UTF-8 names accepted')
check(not m.name_ok('') and not m.name_ok('.') and not m.name_ok('..') and not m.name_ok('a/b') and not m.name_ok('a\\b'),'separators and dot entries refused')
check(not m.name_ok('a\nb') and not m.name_ok('a\0b') and not m.name_ok('.hg633-upload-x'),'control characters and temp names refused')
check(m.clean_upload_name('C:\\x\\y<z>?.txt')=='y_z__.txt' and m.clean_upload_name(u)==u and m.clean_upload_name('..')==nil and m.clean_upload_name('a. . ')=='a','upload names cleaned')
check(m.folder_ok('share') and m.folder_ok('') and m.folder_ok('My files_1') and not m.folder_ok('../etc') and not m.folder_ok('a/b') and not m.folder_ok('.x'),'share folder names')
local root='/tmp/hg633-usb-storage-test'
os.execute('rm -rf '..root);assert(fs.mkdir(root,700));assert(fs.mkdir(root..'/d',700));fs.writefile(root..'/d/f','x');fs.symlink('/etc',root..'/link')
check(m.resolve(root,'')==root and m.resolve(root,'d')==root..'/d' and select(2,m.resolve(root,'d//f/'))=='d/f','resolve below the root')
check(not m.resolve(root,'../etc') and not m.resolve(root,'d/../../etc') and not m.resolve(root,'link') and not m.resolve(root,'link/passwd') and not m.resolve(root,'missing'),'traversal, links and missing paths refused')
local rows=m.list(root);check(#rows==1 and rows[1].name=='d' and rows[1].dir,'listing hides links')
check(m.unique(root..'/d','f')=='f (2)' and m.unique(root..'/d','new')=='new','unique names')
fs.mkdir(root..'/d/e',700);fs.writefile(root..'/d/e/g','y');fs.symlink('/etc/passwd',root..'/d/e/l')
check(m.remove(root..'/d') and not fs.lstat(root..'/d') and fs.stat('/etc/passwd'),'recursive delete removes links, never their targets')
os.execute('rm -rf '..root)
print('USB_STORAGE_PATH_TESTS_PASSED '..n)
