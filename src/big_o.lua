-- Bind the independently discovered inventory to ordinary profiler cases.
-- The history, sampling, approval and comparison policies stay in the runner.
local discovery=require('discovery')
local config=require('config')
local M={}
local function text(s)
	return type(s)=='string' and s:find('%S') and not s:find('%c')
end
local function inventory(sources,read)
	local rows,paths,symbols,claims={},{},{},{}
	assert(type(sources)=='table' and #sources>0,'big_o.sources must be a nonempty list')
	for i in pairs(sources) do
		assert(type(i)=='number' and i>=1 and i<=#sources,'big_o.sources must be a list')
	end
	for _,entry in ipairs(sources) do
		local path=entry.path
		assert(text(path) and not path:match('^/') and not ('/'..path..'/'):find('/../',1,true),
			'big_o requires a relative source path')
		assert(not paths[path],'duplicate source '..path)
		paths[path]=true
		local found=discovery.scan(path,entry.module,read(path))
		assert(#found>0,path..': no named functions discovered')
		local fixed=entry.fixed or {}
		local used={}
		for _,row in ipairs(found) do
			local name,d=row.name,row.claim
			local where=path..':'..row.line..' '..name..': '
			assert(not symbols[name],where..'duplicate qualified function')
			symbols[name]=true
			if fixed[name]~=nil then
				assert(not d and text(fixed[name]),where..'fixed input requires a reason and no growth declaration')
				row.fixed=fixed[name]
				used[name]=true
			else
				assert(d,where..'missing @big_o')
				assert(config.name(d.id),where..'invalid workload id')
				assert(not claims[d.id],where..'duplicate workload id '..d.id)
				assert(text(d.n) and text(d.work),where..'n and work must name the dimension and unit')
				assert(text(d.model) and d.model:match('^O%(.+%)$'),where..'invalid model')
				assert(d.basis==nil or d.basis=='worst' or d.basis=='expected' or d.basis=='amortized',
					where..'invalid basis')
				claims[d.id]={value=d}
			end
			rows[#rows+1]=row
		end
		for name in pairs(fixed) do assert(used[name],path..': stale fixed input exemption '..name) end
	end
	return rows,claims
end
function M.bind(cfg,read)
	local rows,claims=inventory(cfg.big_o and cfg.big_o.sources,read)
	assert(next(claims),'no @big_o workloads declared')
	for _,case in ipairs(cfg.cases) do
		if case.big_o~=nil then
			local id=case.big_o
			local claim=assert(claims[id],case.name..': unknown @big_o id '..tostring(id))
			local comparison=case.comparison or 'growth'
			assert(not claim[comparison],id..': duplicate '..comparison..' case')
			assert(case.mode=='cg',id..': both cases must run in cg mode')
			assert(case.metric=='operations' or case.metric=='cpu_ns',id..': invalid work metric')
			assert(text(case.definition),case.name..': version the fixture in definition')
			if comparison=='absolute' then
				assert(#case.sizes==1,case.name..': expected one fixed size')
			else
				assert(#case.sizes>=4,case.name..': sweep at least four sizes')
			end
			claim[comparison]=case
			case.declaration=claim.value
			case.definition=claim.value['function']..'/'..id..'/'..case.definition
		end
	end
	for id,c in pairs(claims) do
		assert(c.growth,id..': missing growth case')
		assert(c.absolute,id..': missing absolute case')
		assert(c.growth.definition==c.absolute.definition,id..': different fixture versions')
	end
	return rows
end
return M
