local define, test_dir = ...

local piper = require('piper')
local function fresh(configure)
	local configured_opts
	local root = piper(function(new, root_opts, parent)
		configured_opts = root_opts
		if configure then
			configure(new, root_opts, parent)
		end
	end)
	return root, configured_opts
end

define("command creation and default resolution", function()
	local p, opts = fresh()
	local cmd = p.echo("hello", 1)

	ok(type(cmd) == "table", "indexing piper creates a command table")

	local ctx = cmd[nil]
	ok(type(ctx) == "table", "[nil] resolves with the default resolver")
	ok(ctx.name == "echo", "command name is kept in the context")
	ok(ctx.args[1] == "hello" and ctx.args[2] == 1, "arguments are kept in the context")
	ok(ctx.args.n == 2, "the argument count is kept in the context")
	ok(ctx.from_call == true, "a called command is marked as coming from a call")
	ok(type(ctx.cache) == "table", "context contains a cache table")
	ok(ctx.parent == p, "a first-level command parents the root table")

	local other = p.echo()[nil]
	ok(ctx ~= other, "each resolution produces a fresh context")
	ok(other.parent == p, "the root parent is shared across resolutions")
	ok(other.args.n == 0, "the argument count is present for empty calls")

	local holes = p.echo("a", nil, "c")[nil]
	ok(
		holes.args.n == 3 and holes.args[1] == "a" and holes.args[2] == nil and holes.args[3] == "c",
		"the argument count includes holes"
	)

	ok((p["hyphenated-name"]()[nil]).name == "hyphenated-name", "string indexing works for tricky names")

	local default_root = piper()
	local default_mt = getmetatable(default_root)
	local default_exposed = 0
	for _ in pairs(default_mt) do
		default_exposed = default_exposed + 1
	end
	ok(default_exposed == 1 and type(default_mt.set_creator) == "function", "a fresh root exposes only set_creator")

	local configured_exposed = 0
	for _ in pairs(getmetatable(p)) do
		configured_exposed = configured_exposed + 1
	end
	ok(configured_exposed == 0, "helper-created roots do not expose set_creator")
	ok(type(opts.get_resolver()) == "function", "the default resolver is readable from root options")
	ok(type(opts.get_creator()) == "function", "the installed creator is readable from root options")
	ok(type(opts.get_option_passer()) == "function", "the default option passer is readable from root options")
end)

define("helper function form", function()
	local seen = {}
	local root = piper(function(new, root_opts, parent)
		table.insert(seen, { new = new, parent = parent, opts = root_opts })
		root_opts.set_resolver(function(self, resolve)
			return "helper:" .. resolve(self).name
		end)
	end)

	ok(type(root) == "table", "piper(creator) returns a configured root")
	ok(#seen == 1 and seen[1].new == root, "the creator runs immediately for the returned root")
	ok(getmetatable(root).set_creator == nil, "the helper form removes the exposed set_creator")
	ok(root.echo()[nil] == "helper:echo", "the configured resolver is installed")

	local clone = root[nil]
	ok(clone ~= root, "root[nil] clones the configured root")
	ok(#seen == 2 and seen[2].parent == root, "the creator runs again for clones")
	ok(getmetatable(clone).set_creator == nil, "clones also hide the exposed set_creator")
	ok(clone.echo()[nil] == "helper:echo", "clones keep the configured resolver")

	local by_field = piper.piper(function(_, root_opts, _)
		root_opts.set_resolver(function(self, resolve)
			return "field:" .. resolve(self).name
		end)
	end)
	ok(by_field.foo()[nil] == "field:foo", "piper.piper(creator) uses the same helper form")
end)

define("root option newindex helper", function()
	local root, opts = fresh(function(new, root_opts, _)
		root_opts.set_meta("__newindex", root_opts.newindex("opts"))
		root_opts.set_child_meta("__newindex", root_opts.newindex("opts"))
		getmetatable(new).opts = {}
	end)

	ok(opts.newindex == piper.newindex, "root options expose the piper newindex helper")
	root.verbose = true
	ok(getmetatable(root).opts.verbose == true, "root_opts.newindex writes root options into opts")

	local cmd = root.echo()
	cmd.retry = 3
	cmd[{ "env", "HOME" }] = "/tmp"
	ok(getmetatable(cmd).opts.retry == 3, "root_opts.newindex writes child options into opts")
	ok(getmetatable(cmd).opts.env.HOME == "/tmp", "root_opts.newindex supports nested child option keys")
end)

define("indexed and called contexts are independent", function()
	local p = fresh()
	local pending = p.hello.goodbye
	local called = pending("x")

	local pending_ctx, called_ctx = pending[nil], called[nil]

	ok(pending_ctx ~= called_ctx, "index and call produce separate contexts")
	ok(pending_ctx.from_call == false and called_ctx.from_call == true, "only the call is from_call")
	ok(pending_ctx.args[1] == nil and called_ctx.args[1] == "x", "arguments do not leak between contexts")
	ok(pending_ctx.cache ~= called_ctx.cache, "each context has its own cache")
	ok(pending_ctx.name == "goodbye" and called_ctx.name == "goodbye", "both nodes keep the indexed name")

	ok(pending_ctx.parent.name == "hello", "the indexed node parents the preceding key")
	ok(called_ctx.parent.name == "hello", "the called node parents the preceding key, not a duplicate goodbye")
	ok(called_ctx.parent.from_call == false, "the preceding key is an indexed command")
	ok(pending_ctx.parent.parent == p and called_ctx.parent.parent == p, "both chains reach the root")
end)

define("nested commands", function()
	local p = fresh()
	local inner = p.inner(1)
	local outer = p.outer(inner, "x", { plain = true })[nil]

	ok(outer.name == "outer", "outer command name is kept")
	ok(type(outer.args[1]) == "table" and outer.args[1].name == "inner", "nested commands become cleaned contexts")
	ok(outer.args[1].args[1] == 1, "nested command arguments are kept")
	ok(outer.args[1].from_call == true, "nested called commands are marked as calls")
	ok(outer.args[2] == "x", "plain arguments are untouched")
	ok(
		type(outer.args[3]) == "table" and outer.args[3].plain == true and outer.args[3].name == nil,
		"plain tables are not cleaned"
	)

	local deep = p.a(p.b(p.c()))[nil]
	ok(deep.args[1].args[1].name == "c", "deeply nested commands are cleaned recursively")
end)

define("chained command creation", function()
	local p = fresh()

	local bar = p.foo().bar("x")[nil]
	ok(bar.name == "bar", "children can create grandchildren")
	ok(bar.args[1] == "x", "grandchild arguments are kept")
	ok(bar.parent.name == "foo" and bar.parent.from_call == true, "the parent is the called foo command")
	ok(bar.parent.parent == p, "the chain continues to the root")

	local deep = p.only().child().deep()[nil]
	ok(deep.name == "deep", "any number of chained calls is allowed")

	local colon = p.first:second("x")[nil]
	ok(colon.name == "second", "colon chains use the indexed name")
	ok(type(colon.args[1]) == "table" and colon.args[1].name == "first", "colon chaining passes the receiver first")
	ok(colon.args[2] == "x", "colon chaining keeps explicit arguments after the receiver")
end)

define("indexed keys become the parent chain", function()
	local p = fresh()

	local cmd = p.somecommand.something("arg")[nil]
	ok(cmd.name == "something", "the last indexed key is the command name")
	ok(cmd.args[1] == "arg", "call arguments are kept alongside indexed keys")
	ok(cmd.from_call == true, "the final indexed key is the called command")
	ok(cmd.parent.name == "somecommand" and cmd.parent.from_call == false, "earlier keys become indexed parents")
	ok(cmd.parent.parent == p, "the indexed parent reaches the root")

	local multi = p.git.config.user("x")[nil]
	ok(multi.name == "user", "the final key names the command")
	ok(multi.parent.name == "config", "the immediately preceding key is the parent")
	ok(multi.parent.parent.name == "git", "earlier keys keep accumulating as parents")
	ok(multi.parent.parent.parent == p, "the indexed chain reaches the root")
	ok(multi.args[1] == "x", "multi-key calls keep their arguments")

	local parent = p.alpha()
	local a = parent.beta.left()[nil]
	local b = parent.beta.right()[nil]
	ok(a.name == "left" and b.name == "right", "sibling chains keep their own indexed names")
	ok(a.parent.name == "beta" and b.parent.name == "beta", "siblings share the indexed parent name")
	ok(a.parent.parent.name == "alpha" and a.parent.parent.from_call == true, "the chain reaches the called parent")
	ok(a.meta ~= b.meta and a.cache ~= b.cache, "each command has its own options and cache")
end)

define("resolver and collected contexts", function()
	local seen = {}
	local p = fresh(function(_, root_opts, _)
		root_opts.set_resolver(function(self, resolve)
			local ctx = resolve(self)
			table.insert(seen, { ctx = ctx, resolve = resolve })
			return "done"
		end)
	end)

	local cmd = p.somecommand.something()
	ok(cmd[nil] == "done", "the command resolves with a custom resolver")
	ok(seen[1].ctx.name == "something", "the resolver sees the called command name")
	local indexed_parent = seen[1].resolve(seen[1].ctx.parent)
	ok(indexed_parent ~= nil and indexed_parent.name == "somecommand", "the resolver can collect the indexed parent")

	local chained = cmd:nextcommand()
	ok(chained[nil] == "done", "chained commands still resolve")
	ok(seen[2].ctx.name == "nextcommand", "the chained command keeps its own name")

	local parent_ctx = seen[2].resolve(seen[2].ctx.parent)
	ok(type(parent_ctx) == "table" and parent_ctx.name == "something", "the stored parent is collectable")
	local grandparent_ctx = seen[2].resolve(parent_ctx.parent)
	ok(type(grandparent_ctx) == "table" and grandparent_ctx.name == "somecommand", "the indexed parent is collectable too")

	local checker
	local captured
	local plain = fresh(function(_, root_opts, _)
		root_opts.set_resolver(function(self, resolve)
			checker = resolve
			captured = resolve(self)
			return "done"
		end)
	end)
	local outer = plain.outer(plain.somecommand.something())
	ok(outer[nil] == "done", "the outer command resolves")
	ok(captured.name == "outer", "the resolver captured the outer command")
	local inner = checker(captured.args[1])
	ok(type(inner) == "table" and inner.name == "something", "nested commands are collectable by the checker")
	local inner_parent = checker(inner.parent)
	ok(type(inner_parent) == "table" and inner_parent.name == "somecommand", "collected nested commands keep their indexed parent")
end)

define("parent lineage", function()
	local p = fresh()

	local first = p.foo("a")
	local first_ctx = first[nil]
	ok(first_ctx.parent == p, "first-level commands remember the root table")
	ok(first_ctx.args[1] == "a", "parent metadata does not displace command arguments")

	local first_again = first[nil]
	ok(first_ctx ~= first_again, "each resolution still gets a fresh context")
	ok(first_ctx.parent == first_again.parent, "the root parent is shared across resolutions")

	local child = first.bar("b")
	local child_ctx = child[nil]
	ok(child_ctx.parent ~= nil and child_ctx.parent.name == "foo", "dot-chained commands remember the parent command")
	ok(child_ctx.parent.args[1] == "a", "the cleaned parent keeps its own arguments")
	ok(child_ctx.args[1] == "b", "dot chaining keeps only explicit arguments")
	ok(child_ctx.args[1] ~= child_ctx.parent, "the parent is not injected into args")

	local grandchild = child:baz("c")
	local grandchild_ctx = grandchild[nil]
	ok(grandchild_ctx.parent ~= nil and grandchild_ctx.parent.name == "bar", "colon-chained commands remember the parent")
	ok(grandchild_ctx.args[1].name == "bar", "colon chaining still passes the receiver as the first argument")
	ok(grandchild_ctx.args[2] == "c", "colon chaining keeps explicit arguments after the receiver")
end)

define("collecting a stored parent", function()
	local captured
	local p = fresh(function(_, root_opts, _)
		root_opts.set_resolver(function(self, resolve)
			captured = { ctx = resolve(self), resolve = resolve }
			return "done"
		end)
	end)

	local parent = p.foo("a")
	local child = parent.bar("b")
	ok(child[nil] == "done", "resolver runs for the child command")

	local parent_ctx = captured.resolve(captured.ctx.parent)
	ok(type(parent_ctx) == "table", "the stored parent can be collected")
	ok(parent_ctx.name == "foo", "collecting the parent returns its cleaned context")
	ok(parent_ctx.args[1] == "a", "the collected parent keeps its arguments")

	ok(captured.resolve(parent_ctx.parent) == nil, "the root parent is not itself a collectable command")
end)

define("option assignment", function()
	local p = fresh()
	local cmd = p.echo()
	cmd.plain = 1
	cmd[{ "nested", "value" }] = 2

	local ctx = cmd[nil]
	ok(ctx.meta.plain == 1, "assigning a key sets a top level option")
	ok(ctx.meta.nested.value == 2, "a key list sets a nested option")

	cmd[{ "nested" }] = { extra = 3 }
	ctx = cmd[nil]
	ok(ctx.meta.nested.value == 2, "single key assignment deep merges tables")
	ok(ctx.meta.nested.extra == 3, "single key assignment adds new table values")

	cmd[{ "plain" }] = "replaced"
	ctx = cmd[nil]
	ok(ctx.meta.plain == "replaced", "single key assignment replaces non table values")
	ok(getmetatable(cmd) == ctx.meta, "the metatable exposes the live options table")

	local a, b = p.a(), p.b()
	a.only_on_a = true
	ok(b[nil].meta.only_on_a == nil, "siblings have independent option tables")

	local inheritor = fresh()
	inheritor.opts = { base = "root" }
	ok(inheritor.child()[nil].meta.opts.base == "root", "children inherit values under opts")
	ok(inheritor.child()[nil].meta.base == nil, "top-level meta values are not inherited")
end)

define("option passers", function()
	local p = fresh()
	p.opts = { base = "root", shared_ref = { a = 1 } }

	local ctx = p.child()[nil]
	ok(ctx.meta.opts.base == "root", "default option passer copies parent opts")
	ok(ctx.meta.opts.shared_ref == getmetatable(p).opts.shared_ref, "default option passer shares nested opts tables")

	local custom, custom_opts = fresh(function(_, root_opts, _)
		root_opts.set_option_passer(function(parent_meta, ctx)
			local copy = {}
			for k, v in pairs(parent_meta.opts or {}) do
				copy[k] = v
			end
			copy.injected = true
			copy.last_name = ctx.name
			copy.from_call = ctx.from_call
			copy.ctx_has_no_meta = ctx.meta == nil
			return { opts = copy }
		end)
	end)
	custom.opts = { base = "from parent" }

	local child = custom.child()[nil]
	ok(child.meta.opts.injected == true, "custom option passer can add options")
	ok(child.meta.opts.base == "from parent", "custom option passer receives parent opts")
	ok(child.meta.opts.last_name == "child", "custom option passer receives the command name")
	ok(child.meta.opts.from_call == true, "custom option passer receives the from_call flag")
	ok(child.meta.opts.ctx_has_no_meta == true, "option passer context omits the new command's meta")
	ok(custom.child().grand()[nil].meta.opts.injected == true, "custom option passer applies to grandchildren")
	ok(type(custom_opts.get_option_passer()) == "function", "option passer can be read back")
end)

define("option passer call states", function()
	local calls = {}
	local p = fresh(function(_, root_opts, _)
		root_opts.set_option_passer(function(parent_meta, ctx)
			table.insert(calls, {
				name = ctx.name,
				from_call = ctx.from_call,
				args = ctx.args,
				has_meta = ctx.meta ~= nil,
			})
			return { opts = {} }
		end)
	end)

	local pending = p.foo
	local called = pending(1, 2)
	ok(calls[1].name == "foo" and calls[1].from_call == false, "indexing calls the passer with from_call=false")
	ok(calls[2].name == "foo" and calls[2].from_call == true, "calling calls the passer with from_call=true")
	ok(calls[1].has_meta == false and calls[2].has_meta == false, "option passer contexts omit meta")
	ok(calls[2].args[1] == 1 and calls[2].args[2] == 2, "option passer context includes the call arguments")
end)

define("message from the option passer", function()
	local p = fresh(function(_, root_opts, _)
		root_opts.set_option_passer(function()
			return { opts = {} }, "hello"
		end)
	end)

	ok(p.foo()[nil].message == "hello", "the passer's second return becomes the command message")
	ok(p.foo().bar()[nil].message == "hello", "children keep the message from their indexed parent")
end)

define("option passer sees the previous message", function()
	local seen = {}
	local p = fresh(function(_, root_opts, _)
		root_opts.set_option_passer(function(parent_meta, ctx)
			table.insert(seen, { message = ctx.message })
			return { opts = {} }, (ctx.message or "") .. "x"
		end)
	end)

	local pending = p.foo
	local called = pending()
	local child = called.bar
	local child_ctx = child[nil]

	ok(seen[1].message == nil, "the first option passer sees no inherited message")
	ok(seen[2].message == "x", "calling a pending node sees the message returned for that node")
	ok(seen[3].message == "xx", "indexing a called node sees the message returned for that node")
	ok(child_ctx.message == "xx", "the resolver sees the message inherited by the child")
end)

define("special call action", function()
	local seen = {}
	local p, opts = fresh(function(_, root_opts, _)
		root_opts.set_special_call_action(function(SKIP, self, ...)
			table.insert(seen, { SKIP = SKIP, self = self, args = { ... } })
			return SKIP
		end)
	end)

	local called = p.foo(1)
	ok(#seen == 0, "the first call on a pending node does not invoke the action")

	local again = called("x")
	ok(#seen == 1, "a call on an already-called command invokes the action")
	ok(seen[1].self == called, "the action receives the called command as self")
	ok(type(seen[1].SKIP) == "table", "the action receives a SKIP token as its first argument")
	ok(seen[1].args[1] == "x", "the action receives the new call arguments")
	ok(type(again) == "table" and again[nil].name == "foo", "returning SKIP falls through to normal call behavior")
	ok(type(opts.get_special_call_action()) == "function", "the action can be read back")
end)

define("special call action inline resolve", function()
	local p = fresh(function(_, root_opts, _)
		root_opts.set_special_call_action(function(SKIP, self, mode)
			if mode == "myresolve" then
				return self[nil]
			end
			return SKIP
		end)
	end)

	local cmd = p.hello.goodbye("aaa").oof("b"):c(2)
	local via_variable = cmd("myresolve")
	ok(type(via_variable) == "table", "a second call can return resolver output")
	ok(via_variable.name == "c", "the resolved command is the already-called c")
	ok(via_variable.args[1].name == "oof" and via_variable.args[2] == 2, "the resolved command keeps its original call arguments")
	ok(via_variable.parent.name == "oof", "the resolved command keeps its parent chain")

	local inline = p.hello.goodbye("aaa").oof("b"):c(2) "myresolve"
	ok(type(inline) == "table" and inline.name == "c", "the inline string-call sugar works")
end)

define("special call action intercept values", function()
	local p = fresh(function(_, root_opts, _)
		root_opts.set_special_call_action(function(SKIP, self, mode)
			if mode == "false" then
				return false
			elseif mode == "nil" then
				return nil
			elseif mode == "table" then
				return self
			elseif mode == "true" then
				return true
			end
			return SKIP
		end)
	end)

	local cmd = p.foo(1)
	ok(cmd("false") == false, "false is returned as-is")
	ok(cmd("nil") == nil, "nil is returned as-is")
	ok(cmd("table") == cmd, "tables are returned as-is")
	ok(cmd("true") == true, "booleans are returned as-is")
	ok(type(cmd("fallthrough")) == "table", "returning SKIP falls through")
end)

define("special call action multiple returns", function()
	local p = fresh(function(_, root_opts, _)
		root_opts.set_special_call_action(function(SKIP, self, mode)
			if mode == "gap" then
				return "a", nil, "c"
			elseif mode == "trailing" then
				return "a", nil
			elseif mode == "none" then
				return
			elseif mode == "skip" then
				return SKIP, "ignored"
			end
			return SKIP
		end)
	end)

	local cmd = p.foo()

	local a, b, c = cmd("gap")
	ok(a == "a" and b == nil and c == "c", "gaps in returned values are preserved")
	ok(select("#", cmd("gap")) == 3, "the return count includes gaps")

	local d, e = cmd("trailing")
	ok(d == "a" and e == nil, "trailing nils are returned")
	ok(select("#", cmd("trailing")) == 2, "the return count includes trailing nils")

	ok(select("#", cmd("none")) == 0, "zero returns stay zero returns")
	ok(type(cmd("skip")) == "table", "SKIP falls through even with extra returns")
end)

define("root call customization", function()
	local seen
	local p, opts = fresh()
	opts.set_meta("__call", function(self, a, b)
		seen = { self = self, a = a, b = b }
		return "called"
	end)

	ok(p("one", "two") == "called", "set_meta can install a root __call")
	ok(seen.self == p and seen.a == "one" and seen.b == "two", "root __call receives its arguments")
end)

define("custom resolvers", function()
	local captured
	local p = fresh(function(_, root_opts, _)
		root_opts.set_resolver(function(self, resolve)
			local ctx = resolve(self)
			captured = {
				ctx = ctx,
				self = self,
				last = ctx.cache,
				resolve = resolve,
			}
			return "done"
		end)
	end)

	local cmd = p.run("a")
	ok(cmd[nil] == "done", "custom resolver return value is used")
	ok(captured.ctx.name == "run", "resolver receives the cleaned context")
	ok(captured.ctx.args[1] == "a", "resolver sees command arguments")
	ok(captured.self == cmd, "resolver receives the command it resolves")
	ok(type(captured.last) == "table", "resolver receives the shared cache table")
	ok(type(captured.resolve) == "function", "resolver receives the resolve checker")

	ok(captured.resolve(cmd) ~= nil, "resolve recognizes a piper command")
	ok(captured.resolve(cmd).name == "run", "resolve returns a cleaned context")
	ok(captured.resolve({}) == nil, "resolve ignores plain tables")
	ok(captured.resolve("not a command") == nil, "resolve ignores non tables")
	ok(captured.resolve(p) == nil, "resolve ignores the root table")
end)

define("cache", function()
	local p = fresh(function(_, root_opts, _)
		root_opts.set_resolver(function(self, resolve)
			local ctx = resolve(self)
			local cache = ctx.cache
			local n = (cache.ok or 0) + 1
			cache.ok = n -- piper does not populate cache; the resolver owns it
			return n
		end)
	end)

	local cmd = p.count()
	ok(cmd[nil] == 1, "cache starts empty on first resolution")
	ok(cmd[nil] == 2, "shared cache persists across resolutions")
	ok(cmd[nil] == 3, "resolving again keeps building on cached value")
end)

define("resolver errors", function()
	local p = fresh(function(_, root_opts, _)
		root_opts.set_resolver(function()
			error("resolver exploded")
		end)
	end)

	local success, err = pcall(function()
		return p.boom()[nil]
	end)
	ok(success == false, "resolver errors propagate to the caller")
	ok(tostring(err):find("resolver exploded", 1, true) ~= nil, "error message is preserved")
end)

define("cloning with the creator", function()
	local p = fresh()
	local clone = p[nil]
	ok(type(clone) == "table" and clone ~= p, "[nil] on the root creates a new table")
	ok((clone.echo("x")[nil]).name == "echo", "default clone still creates commands")

	local configured, root_opts = fresh(function(_, opts, _)
		local parent_opts = opts
		opts.set_resolver(function(self, resolve)
			local ctx = resolve(self)
			ctx.resolved_by = ctx.cache.ok and "custom resolver again" or "custom resolver"
			return ctx
		end)
		opts.set_option_passer(function(meta)
			local copy = {}
			for k, v in pairs(meta.opts or {}) do
				copy[k] = v
			end
			return { opts = copy, injected = true }
		end)
		opts.set_creator(function(new, new_opts, parent)
			new_opts.set_resolver(parent_opts.get_resolver())
			new_opts.set_option_passer(parent_opts.get_option_passer())
			getmetatable(new).opts = getmetatable(parent).opts
		end)
	end)

	configured.opts = { base = "parent only" }
	local custom = configured[nil]
	ok(custom ~= configured, "custom creator creates a new instance")
	ok((custom.foo()[nil]).resolved_by == "custom resolver", "custom creator can carry the resolver over")
	local child = custom.foo()[nil]
	ok(child.meta.injected == true, "custom creator can carry the option passer over")
	ok(child.meta.opts.base == "parent only", "custom creator can carry options over")
	ok(type(root_opts.get_creator()) == "function", "creator can be read back")
end)

define("secrets", function()
	local p, opts = fresh()
	ok(pcall(function() opts.set_secrets({}, {}) end), "set_secrets accepts two tables")

	local outer = p.outer(p.inner(1))[nil]
	ok(outer.args[1].name == "inner", "nested commands are still detected with new secrets")
	ok(outer.args[1].args[1] == 1, "nested arguments survive new secrets")

	local other = fresh()
	local foreign = p.foreign()
	local mixed = other.outer(foreign)[nil]
	ok(mixed.args[1] == foreign, "commands from another class are not collected")
end)

define("root metatable customization", function()
	local p, opts = fresh()
	opts.set_meta("__tostring", function()
		return "custom root"
	end)
	ok(tostring(p) == "custom root", "set_meta installs a root metamethod")
	ok(type(opts.get_meta("__tostring")) == "function", "get_meta reads the installed metamethod")

	for _, key in ipairs({ "__index", "__metatable", }) do
		ok(not pcall(function() opts.set_meta(key, function() end) end), "set_meta rejects " .. key)
	end
end)

define("child metatable customization", function()
	local p, opts = fresh()
	opts.set_child_meta("__tostring", function()
		return "custom child"
	end)
	ok(tostring(p.foo()) == "custom child", "set_child_meta installs a child metamethod")
	ok(type(opts.get_extra_child_meta("__tostring")) == "function", "get_extra_child_meta reads it back")

	local left, right
	opts.set_child_meta("__concat", function(a, b)
		left, right = a, b
		return "joined"
	end)
	local cmd = p.bar()
	ok(cmd .. "x" == "joined", "custom child __concat is used")
	ok(left == cmd and right == "x", "custom child __concat receives both operands")

	local written = {}
	opts.set_child_meta("__newindex", function(_, k, v)
		written[k] = v
	end)
	local cmd2 = p.baz()
	cmd2.option = 7
	ok(written.option == 7, "child __newindex can be replaced")
	ok(getmetatable(cmd2).option == nil, "replaced __newindex no longer stores options")

	for _, key in ipairs({ "__index", "__call" }) do
		ok(not pcall(function() opts.set_child_meta(key, function() end) end), "set_child_meta rejects " .. key)
	end
end)
