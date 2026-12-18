package.path='./src/?.lua;'..package.path
local json=require('json')
local function inventory(...)
	return require('discovery').scan(...)
end
-- Each source contains one real, unannotated function. Inventory must
-- work before any declaration exists and must ignore strings/comments.
local examples={
	{'ex','#','defmodule M do\n  ','defp scan(xs) when is_list(xs), do: xs\nend','M::scan/1'},
	{'rb','#','class M\n  ','def scan(xs)\n "def fake(xs)"\nend\nend','M#scan'},
	{'lua','--','local s = "function fake(xs)"\n','function M:scan(xs) return xs end','M:scan'},
	{'roc','#','module [scan]\ntext = "fake = |x| x"\n','scan = |xs| xs','scan'},
	{'zig','//','const M = struct {\n  ','pub fn scan(xs: []u8) usize { return xs.len; }\n};','M::scan'},
	{'rs','//','impl M {\n  ','pub fn scan(&self, xs: &[u8]) -> usize { xs.len() }\n}','M::scan'},
	{'c','//','int forward(void);\n','static int *scan(int *xs) { return xs; }','scan'},
}
for _,sample in ipairs(examples) do
	local ext,comment,prefix,body,symbol=unpack(sample)
	for _,module in ipairs({'alpha','beta'}) do
		local path=module..'.'..ext
		local name=module..'::'..symbol
		local function scan(mark)
			local text=prefix..comment..' '..mark..'\n'..body..'\n'
			return inventory(path,module,text)
		end
		local rows=scan('def fake(xs)')
		assert(#rows==1 and rows[1].name==name and not rows[1].claim,ext..' '..json.encode(rows))
		local decl={['function']=name,id='scan_full',work='visits',model='O(n)',n='elements'}
		local row=scan('@big_o '..json.encode(decl))[1]
		assert(row.name==name and row.claim.id==decl.id and row.line>1)
	end
end
print('PASS: seven source inventories with and without declarations across modules')
local function names(ext,src,expected)
	local rows=inventory('fixture.'..ext,'p',src)
	local got={}
	for i,row in ipairs(rows) do got[i]=row.name end
	assert(table.concat(got,',')==expected,ext..' '..json.encode(rows))
end
names('exs',[=[
defmodule Store do
  def get([]), do: nil
  def get([item | _]), do: item
  def get(xs, fallback), do: get(xs) || fallback
end
]=],'p::Store::get/1,p::Store::get/2')
names('lua',[==[
--[=[ function fake() end ]=]
local f = function(x) return x end
function A.g(y) return y end
]==],'p::f,p::A.g')
names('rb','module M\nclass N\ndef self.get(x) = x\nend\nend','p::M::N.get')
names('roc',[=[
str = """
fake = |x| x
"""
# fake2 = |y| y
step =
    |x| x
]=],'p::step')
names('h','/* int fake(int a) { return 0; } */\nint decl(int a);\nstatic inline int id(int a){return a;}','p::id')
names('rs','mod nested { fn id<T>(a:T) -> T {a} }','p::nested::id')
names('zig','extern fn missing() void;\nfn real() void {}','p::real')
assert(not pcall(inventory,'bad.c','bad','int foo( { broken }'))
assert(not pcall(inventory,'bad.xyz','bad','whatever'))
print('PASS: module, clause, overload, multiline, prototype, malformed input and dialect controls')
