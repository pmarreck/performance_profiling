-- Extract names from the concrete syntax of the pinned Roc grammar. A
-- destructure binds by field name or tuple position, never traversal order.
local function child(node,kind)
	if not node then return end
	for _,v in ipairs(node) do if v.kind==kind then return v end end
end
local function parts(node)
	local out={}
	for _,v in ipairs(node) do
		if v.kind~='line_comment' and v.kind~='doc_comment' then out[#out+1]=v end
	end
	return out
end
local function expression(node)
	while node do
		if node.kind=='expr_body' or node.kind=='parenthesized_expr' then
			node=parts(node)[1]
		elseif node.kind=='body_expression' then
			local items=parts(node)
			node=items[#items]
		else
			return node
		end
	end
end
return function(root,source,module,emit,comment)
	local function text(node) return source:sub(node.a,node.b) end
	local owners={}
	local function bind(pattern,rhs,scope,line)
		local value=expression(rhs)
		if not pattern or not value then return end
		if pattern.kind=='identifier_pattern' or pattern.kind=='field_name' then
			if value.kind=='anon_fun_expr' then
				local symbol=scope..'::'..text(pattern)
				owners[value]=symbol
				emit(symbol,line)
			end
		elseif pattern.kind=='record_pattern' and value.kind=='record_expr' then
			local values={}
			for _,field in ipairs(value) do
				if field.kind=='record_field_expr' then
					values[text(child(field,'field_name'))]=child(field,'expr_body')
				end
			end
			for _,field in ipairs(pattern) do
				if field.kind=='record_field_pattern' then
					local p=parts(field)
					bind(p[2] or p[1],values[text(p[1])],scope,line)
				end
			end
		elseif pattern.kind=='tuple_pattern' and value.kind=='tuple_expr' then
			local values=parts(value)
			for i,p in ipairs(parts(pattern)) do bind(p,values[i],scope,line) end
		end
	end
	local function walk(node,scope)
		if node.kind=='line_comment' then
			comment(node.line,text(node))
		elseif node.kind=='opaque_type_def' or node.kind=='nominal_type_def' then
			local name=child(child(node,'apply_type'),'concrete_type')
			if name then scope=scope..'::'..text(name) end
		elseif node.kind=='value_declaration' then
			local left=child(node,'decl_left')
			if left then bind(parts(left)[1],node.fields.body,scope,left.line) end
		end
		for _,v in ipairs(node) do walk(v,owners[v] or scope) end
	end
	walk(root,module)
end
