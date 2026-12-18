-- One isolated project. Only its fixture baselines are ever approved.
package.path='./src/?.lua;'..package.path
local uv=require('luv')
local process=require('process')
local json=require('json')
local cli=uv.cwd()..'/bin/performance-profile'
local tmp=assert(os.getenv('TMPDIR'))
local root=assert(uv.fs_mkdtemp(tmp..'/declarations.XXXXXX'))
local history=assert(uv.fs_mkdtemp(tmp..'/declarations-history.XXXXXX'))
local function write(path,data)
	local f=assert(io.open(root..'/'..path,'wb'))
	assert(f:write(data)); assert(f:close())
end
local function run(expected,...)
	local r=process.run({'luajit',cli,...},{cwd=root})
	assert(r.rc==expected,'unexpected status '..r.rc..' '..r.stderr)
	return r.stdout,r.stderr
end
local function case(name,comparison,sizes,bounds)
	return {name=name,definition='v1',mode='cg',cores=1,big_o='scan_full',metric='operations',
		comparison=comparison,sizes=sizes,bounds=bounds,command={'luajit','measure.lua','{sizes}'}}
end
local config={schema='performance-project/v1',project='scan_example',history_url='file://'..history,
	identity={runtime='LuaJIT',build_mode='optimized',concurrency=1},
	big_o={sources={{path='kernel.lua',module='stats'}}},
	cases={case('scaling','growth',{8,16,32,64},{2,2}),case('fixed','absolute',{32},{1,100000})}}
write('profiling.json',json.encode(config))
local function kernel(passes)
	return [=[-- @big_o {"function":"stats::threshold_scan","id":"scan_full","n":"elements","work":"comparisons","model":"O(n)"}
local function threshold_scan(xs,positive)
	local count
	for _=1,]=]..passes..[=[ do
		count=0
		for i=1,#xs do if positive(xs[i]) then count=count+1 end end
	end
	return count
end
return threshold_scan
]=]
end
write('kernel.lua',kernel('1'))
write('measure.lua',[=[
local scan=dofile('kernel.lua')
local rows={}
for size in arg[1]:gmatch('%d+') do
	local n=tonumber(size)
	local xs,samples={},{}
	for i=1,n do xs[i]=i%2 end
	for j=1,3 do
		local count=0
		local result=scan(xs,function(x) count=count+1; return x>0 end)
		assert(result==n/2)
		samples[j]=count
	end
	rows[#rows+1]={size=n,samples={operations=samples}}
end
print(require('cjson').encode({schema='performance-measurement/v1',correct=true,build_mode='optimized',rows=rows}))
]=])
local function git(...)
	local r=process.run({'git',...},{cwd=root}); assert(r.rc==0,r.stderr)
end
git('init','-q')
git('-c','user.name=Fixture','-c','user.email=fixture@example.invalid','commit','--allow-empty','-qm','fixture')
local function inventory()
	return json.decode((run(0,'inventory','--module','stats','--source','kernel.lua')))
end
assert(inventory()[1].claim.id=='scan_full')
local list=json.decode((run(0,'declarations')))
assert(#list==1 and list[1].name=='stats::threshold_scan')
local function measure(rc) return json.decode((run(rc,'run','--mode','cg','--seed','17'))) end
local initial=measure(3)
assert(#initial==2)
for _,row in ipairs(initial) do
	assert(row.verdict=='UNBASELINED' and row.hardware.case_definition=='stats::threshold_scan/scan_full/v1')
	assert(row.definition.declaration.model=='O(n)')
	run(0,'accept','--run',row.id,'--reason','synthetic linear control')
end
assert(measure(0)[2].verdict=='PASS')
write('kernel.lua',kernel('2'))
local slow=measure(1)
assert(slow[1].verdict=='PASS' and slow[2].verdict=='FAIL')
write('kernel.lua',kernel('#xs'))
assert(measure(1)[1].verdict=='SHAPE_FAIL')
write('kernel.lua',kernel('1'):gsub('%-%- @big_o [^\n]+',''))
assert(inventory()[1].name=='stats::threshold_scan' and inventory()[1].claim==nil)
local _,err=run(1,'run')
assert(err:find('missing @big_o',1,true),err)
print('PASS: declaration, per-function baseline, extra scan, quadratic work and missing declaration')
