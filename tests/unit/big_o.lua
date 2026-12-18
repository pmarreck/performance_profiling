package.path='./src/?.lua;'..package.path
local function bind(...)
	return require('big_o').bind(...)
end
local decl={['function']='stats::threshold_scan',id='scan_full',n='elements',work='comparisons',model='O(n)'}
local function source(d)
	return (d and '// @big_o '..require('json').encode(d)..'\n' or '')..'int threshold_scan(int n) {return n;}'
end
local path='stats.c'
local function cfg()
	local function case(comparison)
		return {name='scan_'..comparison,big_o='scan_full',mode='cg',metric='operations',
			sizes=comparison=='growth' and {100,200,400,800} or {400},cores=1,
			definition='v1',comparison=comparison,bounds={1,comparison=='growth' and 2 or 400}}
	end
	return {big_o={sources={{path=path,module='stats'}}},cases={case('growth'),case('absolute')}}
end
local function probe(c,s)
	return bind(c,function(file) assert(file==path); return s end)
end
local function rejects(msg,c,s)
	local ok,err=pcall(probe,c,s)
	assert(not ok and tostring(err):find(msg,1,true),msg..' expected, got '..tostring(err))
end
local s=source(decl)
rejects('missing @big_o',cfg(),source())
rejects('orphan',cfg(),'// @big_o {}\n')
rejects('malformed',cfg(),'// @big_o bad\n')
rejects('expected @big_o function',cfg(),s:gsub('stats::','wrong::'))
rejects('duplicate',cfg(),s..'\n'..s)
rejects('model',cfg(),s:gsub('O%(n%)',''))
rejects('missing @big_o',cfg(),s..'\nstatic int extra(int v) {return v;}')
local c=cfg(); c.cases[2]=nil; rejects('absolute',c,s)
c=cfg(); c.cases[1].big_o='wrong'; rejects('unknown',c,s)
c=cfg(); c.cases[1].metric='wall_ns'; rejects('metric',c,s)
c=cfg(); c.cases[2].comparison='growth'; rejects('duplicate',c,s)
c=cfg(); c.big_o.sources[2]=c.big_o.sources[1]; rejects('duplicate',c,s)
c=cfg(); c.big_o=nil; rejects('sources',c,s)
c=cfg(); local rows=probe(c,s)
assert(#rows==1 and rows[1].claim.model=='O(n)')
assert(c.cases[1].definition=='stats::threshold_scan/scan_full/v1')
assert(c.cases[2].definition==c.cases[1].definition)
assert(c.cases[1].declaration['function']==decl['function'])
print('PASS: missing, stale, duplicate, incomplete and unsigned-off workload protection')
local extra=s..'\nstatic int fixed(int v) {return v;}'
c=cfg(); c.big_o.sources[1].fixed={['stats::fixed']='single scalar'}
assert(probe(c,extra)[2].fixed=='single scalar')
c=cfg(); c.big_o.sources[1].fixed={['stats::removed']='gone'}
rejects('stale',c,s)
c=cfg(); c.cases[1].sizes={8,16}; rejects('four sizes',c,s)
c=cfg(); c.cases[1].definition=''; rejects('version',c,s)
rejects('duplicate workload',cfg(),s..'\n'..s:gsub('threshold_scan','more'))
-- Neither a fixed case nor a growth case may silently switch fixture versions.
c=cfg(); c.cases[2].definition='different'; rejects('fixture version',c,s)
-- An escaped path cannot smuggle an unrelated source into the inventory.
c=cfg(); c.big_o.sources[1].path='../stats.c'; rejects('relative source',c,s)
print('PASS: narrowly scoped fixed inputs, fixture versions and paths')
