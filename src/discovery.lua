-- Inventory named definitions from syntax, then associate adjacent annotations.
-- Source is input data. No macros, imports, configuration or fixtures are executed.
local json=require('json')
local M={}
local extensions={ex='elixir',exs='elixir',rb='ruby',lua='lua',roc='roc',
	zig='zig',rs='rust',c='c',h='c'}
local function child(t,kind)
	for _,v in ipairs(t) do if v.kind==kind then return v end end
end
local function visit(lang,source,root,module,emit,comment)
	local function text(t) return t and source:sub(t.a,t.b) end
	local function walk(t,scope)
		local k,f=t.kind,t.fields
		local function add(label,separator)
			assert(label and #label>0,'unsupported definition at line '..t.line)
			scope=scope..(separator or '::')..label
			emit(scope,t.line)
		end
		if k=='comment' or k=='line_comment' then
			comment(t.line,text(t))
			return
		end
		if lang=='c' and k=='function_definition' then
			local name=f.declarator
			while name and name.kind~='identifier' do
				name=name.fields.declarator or (name.kind=='parenthesized_declarator' and name[1])
			end
			add(text(name))
		elseif lang=='rust' then
			if k=='impl_item' then
				scope=scope..'::'..text(f.type)..(f.trait and ' as '..text(f.trait) or '')
			elseif k=='mod_item' or k=='trait_item' then scope=scope..'::'..text(f.name)
			elseif k=='function_item' then add(text(f.name)) end
		elseif lang=='zig' then
			if k=='variable_declaration' and (child(t,'struct_declaration') or child(t,'union_declaration')
				or child(t,'enum_declaration') or child(t,'opaque_declaration')) then
				scope=scope..'::'..text(child(t,'identifier'))
			elseif k=='function_declaration' and f.body then add(text(f.name)) end
		elseif lang=='lua' then
			if k=='function_declaration' then add(text(f.name))
			elseif k=='assignment_statement' then
				local vars,values=child(t,'variable_list'),child(t,'expression_list')
				if values then
					for i,v in ipairs(values) do
						if v.kind=='function_definition' then
							assert(#values==1 and vars and vars[i],'use one Lua function assignment per statement')
							add(text(vars[i]))
						end
					end
				end
			elseif k=='field' and f.value and f.value.kind=='function_definition' and f.name then
				add(text(f.name))
			end
		elseif lang=='ruby' then
			if k=='class' or k=='module' then scope=scope..'::'..text(f.name)
			elseif k=='method' then add(text(f.name),'#')
			elseif k=='singleton_method' then
				if text(f.object)~='self' then scope=scope..'::'..text(f.object) end
				add(text(f.name),'.')
			end
		elseif lang=='elixir' and k=='call' then
			local op=text(f.target)
			local args=child(t,'arguments')
			local head=args and args[1]
			if head and (op=='defmodule' or op=='defprotocol') then
				scope=scope..'::'..text(head)
			elseif head and (op=='def' or op=='defp' or op=='defmacro' or op=='defmacrop') then
				if head.kind=='binary_operator' and text(head.fields.operator)=='when' then head=head.fields.left end
				-- The operator is anonymous in some grammar releases.
				if head.kind=='binary_operator' and head.fields.left and head.fields.left.kind=='call' then head=head.fields.left end
				assert(head.kind=='call' or head.kind=='identifier','unsupported Elixir head at line '..t.line)
				local params=child(head,'arguments')
				add(text(head.fields.target or head)..'/'..(params and #params or 0))
			end
		end
		for _,v in ipairs(t) do walk(v,scope) end
	end
	walk(root,module)
end

function M.scan(path,module,src)
	local lang=assert(extensions[path:match('%.([^.]+)$')],'unsupported source extension: '..path)
	assert(type(module)=='string' and module:find('%S'),'module name required')
	assert(type(src)=='string' and not src:find('\0',1,true) and #src<2^32,'invalid source')
	local rows,marks,seen={},{},{}
	local function problem(line,msg) error(path..':'..line..': '..msg,0) end
	local function comment(line,raw)
		local body=raw:match('^//%s*(.*)') or raw:match('^%-%-%s*(.*)') or raw:match('^#%s*(.*)')
		if body and body:match('^@big_o') then
			local ok,claim=pcall(json.decode,body:match('^@big_o%s+(.+)') or '')
			if not ok or type(claim)~='table' then problem(line,'malformed @big_o JSON') end
			if marks[line] then problem(line,'duplicate @big_o') end
			marks[line]=claim
		end
	end
	local function emit(name,line)
		local claim=marks[line-1]
		if claim then
			marks[line-1]=nil
			if claim['function']~=name then problem(line,'expected @big_o function '..name) end
		end
		if seen[name] then
			if lang~='elixir' or claim then problem(line,'duplicate definition or claim for '..name) end
			return -- One declaration on the first clause of a name/arity.
		end
		seen[name]=true
		rows[#rows+1]={name=name,line=line,path=path,claim=claim}
	end
	local ok,root=pcall(require('syntax'),lang,src)
	if not ok then error(path..': '..root,0) end
	if lang=='roc' then
		require('roc_inventory')(root,src,module,emit,comment)
	else
		visit(lang,src,root,module,emit,comment)
	end
	for line in pairs(marks) do problem(line,'orphan @big_o') end
	return rows
end
return M
