-- Roc 0.1 named lambdas. Mask string/character literals and comments before
-- recognizing bindings. This is a narrow lexical adapter, not a type checker.
return function(src,module,emit,comment)
	local triple,pending,line=false,nil,0
	for raw in (src..'\n'):gmatch('([^\n]*)\n') do
		line=line+1
		local i,code=1,{}
		while i<=#raw do
			local c=raw:sub(i,i)
			if triple then
				local _,stop=raw:find('"""',i,true)
				if not stop then break end
				i=stop+1
				triple=false
			elseif c=='#' then
				comment(line,raw:sub(i))
				break
			elseif raw:sub(i,i+2)=='"""' then
				triple=true
				i=i+3
				code[#code+1]='_'
			elseif c=='"' or c=="'" then
				i=i+1
				while i<=#raw and raw:sub(i,i)~=c do
					i=i+(raw:sub(i,i)=='\\' and 2 or 1)
				end
				assert(i<=#raw,'unterminated Roc literal on line '..line)
				i=i+1
				code[#code+1]='_'
			else
				code[#code+1]=c
				i=i+1
			end
		end
		local s=table.concat(code)
		if s:find('%S') then
			if pending and s:match('^%s*|') then emit(module..'::'..pending.name,pending.line) end
			pending=nil
			local name,value=s:match('^%s*([%a_][%w_%.]*[!?]?)%s*=%s*(.*)$')
			if name and value:match('^|') then emit(module..'::'..name,line)
			elseif name and value=='' then pending={name=name,line=line} end
		end
	end
	assert(not triple,'unterminated Roc multiline literal')
end
