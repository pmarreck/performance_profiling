# Per-function Big-O declarations

Start by inspecting one source file. Inventory parses source as data and prints
JSON rows with a qualified name, source path, line and optional claim. It needs
neither a profiling configuration nor a writable history directory.

```sh
performance-profile inventory --source kernel.lua --module stats
```

A stable module prefix separates files with similar names. Use the exact
reported name in a one-line JSON comment immediately above the definition.
Use each language's ordinary line comment marker.

```lua
-- @big_o {"function":"stats::threshold_scan","id":"scan_full","n":"elements","work":"comparisons","model":"O(n)"}
local function threshold_scan(xs, positive)
    local count = 0
    for i = 1, #xs do
        if positive(xs[i]) then count = count + 1 end
    end
    return count
end
return threshold_scan
```

Choose the expected growth before implementation. Give each workload a
project-unique ID, name the input dimension `n`, define the counted `work`
and give a `model` in Big-O notation. Extra dimensions such as `m` can
describe the workload. The optional `basis` is `worst` by default, or
`expected` or `amortized`. Keep the claim public-safe. It is saved with
observations.

## Register and measure

The example below shows the top-level fields to merge into a normal
`profiling.json`. The [integration test](../tests/integration/declarations.lua)
has a complete executable fixture, including the benchmark command.
This example expects exactly one comparison per element.

```json
{
  "big_o": {"sources": [{"path":"kernel.lua","module":"stats"}]},
  "cases": [
    {"name":"scan_growth","big_o":"scan_full","definition":"v1","cores":1,
     "mode":"cg","metric":"operations","comparison":"growth",
     "sizes":[8,16,32,64],"bounds":[2,2],
     "command":["luajit","measure.lua","{sizes}"]},
    {"name":"scan_fixed","big_o":"scan_full","definition":"v1","cores":1,
     "mode":"cg","metric":"operations","comparison":"absolute",
     "sizes":[32],"bounds":[32,32],
     "command":["luajit","measure.lua","{sizes}"]}
  ]
}
```

```sh
performance-profile declarations --config profiling.json
performance-profile run --mode cg --config profiling.json
```

The first command validates and prints the inventory without running code.
The second repeats validation and measures both cases. Put the full cg run
in the project's test suite. A filtered `--case` run is diagnostic only.
Existing projects without these fields retain their existing behavior.

- List relative source files under the config directory. Every discovered
  named function in those files requires a claim. For a genuinely fixed-input
  helper, the source entry can include `"fixed":{"stats::twice":"one scalar"}`.
  Stale exemptions fail. Constant-time access to variable-size data still
  deserves an O(1) claim.
- Use one pair per declaration. Give both cases the same fixture version
  in `definition`. Bind them through `big_o`. The engine prefixes that
  version with the qualified function and ID for historical comparisons.
  Each case retains its own comparison, sizes, metric and hardware cohort.
  A rename starts fresh history. Review the first valid observations before
  explicitly accepting them.
- Declare numerical bounds in the cases. The model describes intent.
  The profiler does not derive tolerances from a formula. Sweep four or
  more doubling sizes and compare every adjacent ratio. Check a single
  representative size in the absolute case to catch a uniform slowdown.
  Choose `operations` or `cpu_ns`. Wall time is a hang backstop.
- The benchmark adapter owns fixture generation, warmup, the call to the
  actual function and independent result validation. For this example,
  inject a counting predicate and check the answer against a known count.
  Verify the two checks reject an extra scan and a quadratic implementation.
  A matching ID alone cannot establish that the command called the right code.

## Discovery scope

| Source | Marker | Example name for module prefix `demo` |
| --- | --- | --- |
| Elixir .ex and .exs | # | `demo::Store::get/1` |
| Ruby .rb | # | `demo::Store#get` or `demo::Store.get` |
| LuaJIT .lua | -- | `demo::Store:get` |
| Roc .roc | # | `demo::get` or `demo::Store::get` |
| Zig .zig | // | `demo::Store::get` |
| Rust .rs | // | `demo::Store::get` |
| C .c and .h | // | `demo::get` |

All seven adapters use Tree-sitter. The flake pins nixpkgs for the runtime
and six grammars. The [Roc grammar](https://github.com/pmarreck/tree-sitter-roc/commit/d50ea9dcebb5410ef990f1e5339590f38d37478e)
is pinned separately for [single-field record patterns](https://github.com/faldor20/tree-sitter-roc/pull/54).
Syntax errors in those grammars fail discovery. Elixir clauses share the
first declaration for a name and arity. Place comments after attributes
and directly before the function. C prototypes and bodyless Zig externs
are excluded.

Roc qualifies nested type methods and local functions under the module
prefix. Recheck old names with `inventory` before migrating an existing case.
It recognizes direct lambdas, including matching literal record fields by
name and tuple elements by position. For example, `{ scan } = { scan: |xs| xs }`
binds `demo::scan`. Give each annotated function its own binding line.
Computed values and references to functions defined elsewhere need separate
review. The parser rejects unsupported syntax without falling back to text
matching. Known gaps in this pin include where aliases and package headers
with no body. Exclude pure manifests from the source list.

Coverage is limited to the listed files and recognized syntax. Check the
inventory on adoption. Anonymous functions, generated or dynamically
defined code, macro expansion, arbitrary dialect extensions and complete
type or namespace resolution are outside this check. Use separate cases
for work the inventory cannot represent.
