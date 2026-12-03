# Piper

Piper builds deferred command trees. You use it to make pipeline builders for anything: shell commands, SQL queries, test DSLs, or your own AST format.

A Piper pipeline has 2 kinds of objects:

- **root** — the configured starting table
- **command** — made by indexing a **root** or indexing or calling a **command**

Indexing a **root** with `nil` calls the creator to configure a fresh copy of the **root**, which Piper then returns. The creator receives a `root_opts` helper table as its second argument.

Indexing a **command** with `nil` calls the resolver.

**commands** are aware if they were created via an indexing or call operation,
and have an associated internal context made available to the resolver.

Piper itself assigns no meaning to command names or arguments.

## Getting a root

```lua
local piper = require("piper")
local root = piper() -- a fresh root with default settings

-- or configure it immediately with the helper form
local configured = piper(function(new, root_opts, parent)
	-- ...
end)
```

`getmetatable(root)` is the root's exposed options table. A fresh root adds exactly one helper: `set_creator`. A root made with the helper form removes it. User assignments to the root also land in this table. The full configuration helper table is **not** stored there; Piper passes it to the creator as `root_opts`.

## Defining your library on top

A creator copies settings onto each new root. It is triggered by indexing with `nil` on the root like `root[nil]`. 

The creator's return value is ignored. Use `root[nil]` to clone and `cmd[nil]` to resolve.

This is the shape used by `shelly.sh`:

```lua
local SECRET, REPLY = {}, {}

local M = require("piper")()
local function creator(new, root_opts, parent)
	-- Setting SECRET and REPLY creates a "class" for your piper configuration.
	-- They will prevent you from resolving results from other piper instances.
	-- And prevent other piper instances from resolving yours.
	-- For instance, a shell builder would not want to interpret
	-- an SQL builder as something to be turned into shell code.
	root_opts.set_secrets(SECRET, REPLY)
	-- make sure the next clone can clone itself
	root_opts.set_creator(creator)
	-- get the exposed options tables
	local new_mt = getmetatable(new)
	local parent_mt = getmetatable(parent)
	-- remove the option from the object metatable
	-- as it no longer needs to be accessible from outside
	new_mt.set_creator = nil

	-- propagate some settings from parent to child
	new_mt.resolved_field_names = {}
	for _, name in ipairs(parent_mt.resolved_field_names or default_resolved_fields) do
		table.insert(new_mt.resolved_field_names, name)
	end

	-- This decorators table is to allow users to add default settings in a controlled way on our final result
	-- see below where they get ran for more information
	new_mt.decorators = {}
	for k, v in pairs(parent_mt.decorators or {}) do
		new_mt.decorators[k] = v
	end

	-- we added a run_cmd option to our resolver
	new_mt.run_cmd = parent_mt.run_cmd or run_cmd

	-- assign values into the nested opts table instead of top level
	root_opts.set_meta("__newindex", root_opts.newindex("opts"))
	root_opts.set_child_meta("__newindex", root_opts.newindex("opts"))
	-- create the opts table by default for convenience
	new_mt.opts = {}

	-- This is where most of the magic happens.
	-- resolver gets self, and a resolve function, to walk the progressively revealed context tree
	-- and returns the result of resolving the chain
	-- (done that way to enable memoization of intermediate values, and to only walk it one time)
	-- it also needs to know about the root's configured run_cmd, so we pass it the root metatable
	root_opts.set_resolver(mkResolver(new_mt))
	-- choose how child instances inherit metatable values from getmetatable
	root_opts.set_option_passer(option_passer)
	-- since you cannot set __call on child values, this allows you to specify actions where possible
	-- it also needs to know about the root's configured resolved_field_names, so we pass it the root metatable
	-- we also pass it the resolver so that it can store values in the commands private context
	root_opts.set_special_call_action(mkSpecialCallAction(new_mt, root_opts.resolve))
	-- auto resolve on tostring
	-- the caching step can also be done on the context.cache fields accessible within the resolver
	-- but this is also a way to do it if desired,
	-- especially if intermediate value caching does not make sense for the problem
	root_opts.set_child_meta("__tostring", function(self)
		local mt = getmetatable(self)
		local result = mt.result
		if not result then
			result = self[nil]
			-- the shelly.sh resolve function does the following line
			-- but from within resolve, but it is here for demonstration
			mt.result = result
		end
		return (tostring(result and result.output or "")):match('^%s*(.-)%s*$')
	end)
	-- and auto tostring on __concat with ..
	root_opts.set_child_meta("__concat", function(a, b)
		return tostring(a) .. tostring(b)
	end)
	-- a root __call can define a clone action by returning self[nil]
	root_opts.set_meta("__call", root_call)

	-- decorators receive only the capabilities you choose to expose
	local capabilities = {
		set_meta = root_opts.set_meta,
		get_meta = root_opts.get_meta,
		set_child_meta = root_opts.set_child_meta,
		get_extra_child_meta = root_opts.get_extra_child_meta,
	}
	for _, f in ipairs(new_mt.decorators) do
		f(new, capabilities, parent)
	end

	-- no return: Piper keeps and returns the configured `new` root
end

-- set the creator on the piper instance
getmetatable(M).set_creator(creator)
-- run the creator; M[nil] returns the configured root
return M[nil]
```

Alternatively, there is a shorthand that takes care of dealing with `set_creator` for you

```lua
local SECRET, REPLY = {}, {}

return require("piper")(function(new, root_opts, parent)
	-- no longer needed
	-- root_opts.set_creator(creator)
	-- getmetatable(new).set_creator = nil

	-- otherwise the same as above...
	root_opts.set_secrets(SECRET, REPLY)
end)
```


## Reference

All setup functions live on the `root_opts` table passed as the creator's second argument. To read or install a setting from outside a creator, capture that table in the creator. A fresh root's exposed `getmetatable(root)` contains only `set_creator` plus user-assigned options; helper-created roots remove `set_creator`.

Settings are shared between a root and the commands built from it. The resolver and secrets are read at resolution time; the option passer and child metamethods are applied when each command is created. A clone made through the creator gets a fresh exposed options table, which the creator must populate.

### `resolve`

`root_opts.resolve(value)` is a one-level cleaned-context resolver bound to that root's settings. It is the same function Piper passes to `resolver(self, resolve)`. `resolve(value)` returns a cleaned context for a command belonging to this builder, or `nil` for plain values, roots, and commands from another builder. It does not invoke the shared resolver or recurse into nested commands.

This is a provided capability, not a setting. A creator can capture `root_opts.resolve` and close over it in hooks it installs.

### `set_resolver(resolver)` / `get_resolver()`

`resolver(self, resolve) -> any` turns a command into its final value. `self` is the exact command table being resolved. `resolve(value)` returns a *cleaned context* for a command belonging to this builder, or `nil` for plain values, roots, and commands from another builder. It does not recurse; the resolver decides which nested values to collect.

The default resolver recursively resolves arguments and parents:

```lua
root_opts.set_resolver(function(self, resolve)
	local function recursive(value)
		local ctx = resolve(value)
		if not ctx then
			return value
		end
		for k, arg in pairs(ctx.args) do
			ctx.args[k] = recursive(arg)
		end
		ctx.parent = recursive(ctx.parent) or ctx.parent
		return ctx
	end
	return recursive(self)
end)
```

A cleaned context is a plain table:

```lua
{
	name      = <string>,   -- the key used to build this command
	meta      = <table>,    -- live exposed metatable / options of the command
	args      = <table>,    -- call arguments in order; nested commands are raw values; args.n is always the argument count, including holes
	cache     = <table>,    -- shared per-command scratch table, initially empty, shared across resolutions
	parent    = <table>,    -- raw root or command this was built from
	message   = <any>,      -- optional second return of the option passer
	from_call = <boolean>,  -- true for called commands, false for indexed commands
}
```

`meta` is shared with the live command, and `cache` is persistent across resolutions, so resolvers should treat them as scratch space rather than rebuilding them. Each resolution produces a fresh context table.

Resolver errors propagate uncaught.

### `set_creator(creator)` / `get_creator()`

`creator(new, root_opts, parent)` is called by `root[nil]`. `new` is a fresh default-configured root, `root_opts` is the full helper table for that new root, and `parent` is the root `[nil]` was applied to. The creator configures `new` in place and returns nothing; Piper always returns `new` from `root[nil]`, ignoring any return value. Returning a replacement object is not supported.

Install the creator on an unconfigured root with `getmetatable(root).set_creator(creator)`, or use `piper(creator)` / `piper.piper(creator)` to install and run it in one step. The helper form automatically calls `root_opts.set_creator` for you on every clone and removes the exposed `set_creator` from configured roots. Inside a manually installed creator, call `root_opts.set_creator(creator)` yourself to make every clone recreate the same configuration. `get_creator()` is available on `root_opts`, not on the exposed metatable.

Nothing is inherited automatically, so the creator copies whatever it needs from `getmetatable(parent)`. Cloning through `root[nil]` never calls the resolver.

### `set_option_passer(passer)` / `get_option_passer()`

`passer(parent_meta, ctx) -> child_meta, message?` is called whenever a command table is created.

- `parent_meta` is `getmetatable(parent)`, the parent's live exposed options table.
- `ctx` is a cleaned context for the command being created, with the same shape as resolver contexts except that `meta` is absent because the new exposed metatable does not exist until the passer returns.
- `ctx.name` is the key that created the command, and `ctx.from_call` is `false` when indexing and `true` when calling. The same node may be stored and then both indexed into and called; each creates a new context.
- `ctx.args`, `ctx.parent`, `ctx.cache`, and `ctx.message` are also available. `ctx.message` is the second return from the option passer that created the parent command, so the value flows down the chain.

The returned table becomes `getmetatable(cmd)` and `ctx.meta` during resolution. The default shallow-copies the whole parent metatable, so top-level values are independent between siblings while nested tables are still shared.

The optional second return becomes `ctx.message` on commands indexed or called from this one and is inherited further down the chain. It is `nil` by default.

The default shallow copies the metatable from parent to child and returns no message.

```lua
root_opts.set_option_passer(function(parent_meta, ctx)
	local meta = {}
	for k, v in pairs(parent_meta) do
		meta[k] = v
	end
	meta.created_by_call = ctx.from_call
	meta.last_name = ctx.name
	return meta, "inherited message"
end)
```

### `set_special_call_action(action)` / `get_special_call_action()`

`action(SKIP, self, ...) -> ...` is called when an **already-called** command is called again. The first call on a pending command always builds a called command and does not invoke the action.

- `self` is the called command.
- `...` are the new call arguments.
- `SKIP` is a unique token. Returning it falls through to normal Piper behavior: another called command with the same name, the new arguments, and the returned command object from the call parent. You might instead wish to return `self` if continuing the chain with the current object rather than a new one after being called a second time is desired.
- Any other return short-circuits the call. All values are returned as-is, including `nil` gaps and trailing `nil`s.

This is the hook for call-based syntax such as option callbacks, result accessors, or operator tokens:

```lua
root_opts.set_special_call_action(function(SKIP, self, token)
	if token == "resolve" then
		return self[nil]
	elseif token == ";" or token == "&&" or token == "||" then
		getmetatable(self).separator = token
		return self
	end
	return SKIP
end)

p.echo("a") "&&" .echo "b" "resolve" -- the action consumes "&&" and "resolve"
```

Piper does not interpret these tokens; it only delivers them to the action.

### `set_secrets(SECRET, REPLY)`

Takes two tables that define the builder's class. A command is recognized as nested (as an argument or by `resolve`) only when it carries the same pair. Different pairs let you pass commands from one builder to another without accidentally resolving them. Both arguments must be tables. Unconfigured builders share the library's default pair.

### `set_meta(key, value)` / `get_meta(key)`

Installs or reads a metamethod on root tables, such as `__call` or `__tostring`. `__index` and `__metatable` are internal and setting them errors.

### `set_child_meta(key, value)` / `get_extra_child_meta(key)`

Installs or reads an extra metamethod on command tables, such as `__tostring`, `__concat`, or `__newindex`. `__index` and `__call` are internal and setting them errors. `__metatable` will recursively update into the values in `getmetatable(cmd)` by key. Use `set_special_call_action` to customize calls on called commands. By default commands have an option writer set as `__newindex` which assigns into the same exposed metatable; overriding it replaces that behavior.

### `newindex(...)`

`root_opts.newindex(...)` is the same option-writer factory as `piper.newindex(...)`. It returns a `__newindex` function that writes into the exposed metatable directly, or into a nested path such as `"opts"`:

```lua
root_opts.set_meta("__newindex", root_opts.newindex("opts"))
root_opts.set_child_meta("__newindex", root_opts.newindex("opts"))
getmetatable(new).opts = {}
```

With those installed, `new.verbose = true` writes to `getmetatable(new).opts.verbose`, and assignments on commands write to `getmetatable(cmd).opts`. A single-key table argument deep-merges table values; a longer key path sets a nested value.

By default, both root and child metatables have `__newindex` set to the result of this function called with no arguments

```lua
cmd.verbose = true
cmd[{ "env", "HOME" }] = "/tmp"  -- meta.env.HOME = "/tmp", creating tables as needed
cmd[{ "env" }] = { USER = "me" } -- deep-merges into meta.env
```

### Object protocol

- `root.name(...)`, `root["name"](...)`, `cmd.name(...)` — build a command. The key becomes `ctx.name`, the arguments become `ctx.args`, and the table it was built from becomes `ctx.parent`.
- `root.a.b(...)`, `cmd.a.b(...)` — index several keys before calling. The **last** key is the command name; earlier keys become parent command tables.
- `cmd:name(...)` — colon syntax is sugar for passing `cmd` as the first argument to the called command.
- `root[nil]` — clone the root through the creator.
- `cmd[nil]` — resolve the command. This can be repeated; a fresh context is produced each time.
- A second call on a called command is handled by the special call action, if one is installed, otherwise the chain continues with the return as the new parent and the same name.
- Any extra behavior comes from metamethods installed with `set_meta` and `set_child_meta` on `root_opts`.

### `require("piper")()`

The module table is callable. `piper()` and `piper.piper()` both return a new default root. Passing a creator to either form — `piper(creator)` or `piper.piper(creator)` — returns a configured root immediately. The helper form re-installs the creator on clones and removes the exposed `set_creator` from configured roots, so the creator does not need to call `set_creator` itself.

`piper.newindex(...)` returns an option writer: with no arguments it writes into the metatable itself at top level; `piper.newindex("opts")` writes into `meta.opts`. The same factory is available inside creators as `root_opts.newindex(...)`. A single-key table argument deep-merges table values; a longer key path sets a nested value.

```lua
local piper = require("piper")
local obj = setmetatable({}, { __metatable = {}, __newindex = piper.newindex() })
obj.answer = 42
print(getmetatable(obj).answer == 42) -- true

local root = piper(function(new, root_opts, _)
	root_opts.set_meta("__newindex", root_opts.newindex("opts"))
	getmetatable(new).opts = {}
end)
```
