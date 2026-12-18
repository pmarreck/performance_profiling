-- Only value types exposed by the pinned Tree-sitter C API cross this boundary.
-- Copy node spans before releasing the tree. Keep libraries live across parses.
local ffi=require('ffi')
local paths=require('json').decode(assert(os.getenv('PERFORMANCE_PARSERS'),'use the packaged CLI or nix develop'))
ffi.cdef[=[
typedef struct TSParser TSParser;
typedef struct TSTree TSTree;
typedef struct TSLanguage TSLanguage;
typedef struct {uint32_t row,column;} TSPoint;
typedef struct {uint32_t context[4]; const void *id; const TSTree *tree;} TSNode;
TSParser *ts_parser_new(void);
void ts_parser_delete(TSParser *);
bool ts_parser_set_language(TSParser *,const TSLanguage *);
TSTree *ts_parser_parse_string(TSParser *,const TSTree *,const char *,uint32_t);
void ts_tree_delete(TSTree *);
TSNode ts_tree_root_node(const TSTree *);
const char *ts_node_type(TSNode);
uint32_t ts_node_start_byte(TSNode);
uint32_t ts_node_end_byte(TSNode);
TSPoint ts_node_start_point(TSNode);
TSPoint ts_node_end_point(TSNode);
bool ts_node_has_error(TSNode);
uint32_t ts_node_named_child_count(TSNode);
TSNode ts_node_named_child(TSNode,uint32_t);
const char *ts_node_field_name_for_named_child(TSNode,uint32_t);
]=]
local ts=ffi.load(paths.runtime)
local grammars={}
local function language(name)
	if not grammars[name] then
		assert(name:match('^%a+$') and name~='runtime' and paths[name],'unsupported grammar')
		ffi.cdef('const TSLanguage *tree_sitter_'..name..'(void);')
		grammars[name]=ffi.load(paths[name])
	end
	return grammars[name]['tree_sitter_'..name]()
end
local function copy(node,depth)
	assert(depth<384,'source nested too deeply')
	local t={kind=ffi.string(ts.ts_node_type(node)),a=ts.ts_node_start_byte(node)+1,
		b=ts.ts_node_end_byte(node),line=ts.ts_node_start_point(node).row+1,
		last=ts.ts_node_end_point(node).row+1,fields={}}
	for i=0,ts.ts_node_named_child_count(node)-1 do
		local field=ts.ts_node_field_name_for_named_child(node,i)
		local child=copy(ts.ts_node_named_child(node,i),depth+1)
		t[#t+1]=child
		if field~=nil then t.fields[ffi.string(field)]=child end
	end
	return t
end
local function parse(lang,src)
	local parser=ts.ts_parser_new()
	assert(parser~=nil,'parser allocation failed')
	ffi.gc(parser,ts.ts_parser_delete)
	assert(ts.ts_parser_set_language(parser,language(lang)),'incompatible parser for '..lang)
	local tree=ts.ts_parser_parse_string(parser,nil,src,#src)
	ffi.gc(parser,nil); ts.ts_parser_delete(parser)
	assert(tree~=nil,'failed to parse '..lang)
	ffi.gc(tree,ts.ts_tree_delete)
	local root=ts.ts_tree_root_node(tree)
	assert(not ts.ts_node_has_error(root),'syntax error or unsupported '..lang..' dialect')
	local result=copy(root,0)
	ffi.gc(tree,nil); ts.ts_tree_delete(tree)
	return result
end
return parse
