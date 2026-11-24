---@class Piper.Context
---@field name any
---@field meta table
---@field args any[]
---@field cache table
---@field parent any
---@field message any
---@field from_call boolean

-- Context passed to option passers: the new command's metatable does not exist yet.
---@class Piper.OptionContext
---@field name any
---@field args any[]
---@field cache table
---@field parent any
---@field message any
---@field from_call boolean

---@alias Piper.ResolveChecker fun(value: any): Piper.Context?
---@alias Piper.Resolver fun(self: Piper.Command|Piper.CommandCalled, resolve: Piper.ResolveChecker): any
---@alias Piper.OptionPasser fun(parent_meta: table, ctx: Piper.OptionContext): table, any?
---@alias Piper.SpecialCallAction fun(SKIP: any, self: Piper.CommandCalled, ...: any): ...any
---@alias Piper.OptionWriter fun(self: table, key: any, value: any)

---The full helper table passed to creators for the root being cloned.
---@class Piper.RootOptions
---@field newindex fun(...: any): Piper.OptionWriter
---@field resolve Piper.ResolveChecker
---@field set_resolver fun(resolver: Piper.Resolver?)
---@field get_resolver fun(): Piper.Resolver?
---@field set_creator fun(creator: Piper.Creator?)
---@field get_creator fun(): Piper.Creator?
---@field set_special_call_action fun(action: Piper.SpecialCallAction?)
---@field get_special_call_action fun(): Piper.SpecialCallAction?
---@field set_option_passer fun(passer: Piper.OptionPasser?)
---@field get_option_passer fun(): Piper.OptionPasser?
---@field set_secrets fun(SECRET: table, REPLY: table)
---@field set_meta fun(key: any, value: any)
---@field get_meta fun(key: any): any
---@field set_child_meta fun(key: any, value: any)
---@field get_extra_child_meta fun(key: any): any

---@alias Piper.Creator fun(new: Piper.Root, root_opts: Piper.RootOptions, parent: Piper.Root)

---A fresh root's __metatable exposes only set_creator; the helper form removes it.
---All other configuration is done through Piper.RootOptions inside a creator.
---@class Piper.RootMeta
---@field set_creator fun(creator: Piper.Creator?)
---@field [any] any

---@class Piper.Root
---@field [any] Piper.Command

-- Pending command (from_call == false). Calling it builds the called command.
---@class Piper.Command
---@field [any] Piper.Command
---@operator call: Piper.CommandCalled

-- Called command (from_call == true). A second call may be intercepted by special_call_action.
---@class Piper.CommandCalled
---@field [any] Piper.Command
---@operator call: ...any

---@class Piper.Module
---@field piper fun(creator?: Piper.Creator): Piper.Root
---@field newindex fun(...: any): Piper.OptionWriter
---@operator call(Piper.Creator?): Piper.Root

-- Not actually secret
-- indexing into the table using this key returns the context
-- used to chain them together.
-- Doing it this way prevents name collisions, nobody else would be able to use this table key
-- Unless they intentionally exfiltrated both SECRET and REPLY (which is possible)
-- but at that point just write a new library to be honest.
-- There should be no reason to need these.
-- The alternative to this method is storing all the tables we create and checking if we created that table
-- And while that would work, it has threading implications and the possibility of memory leaks due to self reference and stuff.
local DEFAULT_SECRET, DEFAULT_REPLY = {}, {}

local unpack_ = unpack or table.unpack
local function pack(...)
	return { n = select("#", ...), ... }
end

local function recUpdate(t, ...)
	for _, src in ipairs({ ... }) do
		for k, v in pairs(src) do
			if type(v) == "table" and type(t[k]) == "table" then
				recUpdate(t[k], v)
			else
				t[k] = v
			end
		end
	end
	return t
end

local function tbl_get(t, default, path)
	local len = #path
	if len == 0 then
		return default
	end
	for i = 1, len do
		if type(t) ~= "table" then
			return default
		end
		t = t[path[i]]
	end
	return t
end

local function setNested(t, value, keys)
	local cur = t
	for i = 1, #keys - 1 do
		local k = keys[i]
		if type(cur[k]) ~= "table" then
			cur[k] = {}
		end
		cur = cur[k]
	end
	cur[keys[#keys]] = value
end

-- change settings in metatable by assigning them to table
local function newindex(...)
	local path = { ... }
	return function(self, key, value)
		local meta = getmetatable(self)
		local options
		if #path > 0 then
			options = tbl_get(meta, nil, path) or {}
			setNested(meta, options, path)
		else
			options = meta
		end
		if type(key) == "table" and key[1] and #key == 1 then
			key = key[1]
			if type(rawget(options, key)) ~= "table" then
				options[key] = value
			else
				recUpdate(options[key], value)
			end
		elseif type(key) == "table" and #key > 1 then
			setNested(options, value, key)
		else
			options[key] = value
		end
	end
end

local function default_resolver(self, resolve)
	local function recursive_resolve(value)
		local ctx = resolve(value)
		if ctx then
			local args = {}
			for k, v in pairs(ctx.args) do
				args[k] = recursive_resolve(v)
			end
			ctx.args = args
			ctx.parent = recursive_resolve(ctx.parent) or ctx.parent
			return ctx
		else
			return value
		end
	end
	return recursive_resolve(self)
end
local function default_option_passer(meta, ctx)
	local new = {}
	for k, v in pairs(meta or {}) do
		new[k] = v
	end
	return new
end

local function clean_ctx(context, meta)
	return {
		name = context.name,
		meta = meta,
		args = context.args,
		cache = context.cache,
		parent = context.parent,
		message = context.message,
		from_call = context.from_call,
	}
end
local function mkResolver(ctx)
	return function(v)
		local ok, reply = pcall(function()
			return v[ctx.shared.SECRET] or nil
		end)
		if ok and type(reply) == "table" and reply.SECRET == ctx.shared.REPLY and type(reply.ctx) == "table" then
			local context = reply.ctx
			local meta = context.meta.__metatable or {}
			context.meta.__metatable = meta
			return clean_ctx(context, meta)
		else
			return nil
		end
	end
end

local __newindex = newindex()

local function mkRootOpts(ctx)
	return {
		newindex = newindex,
		resolve = mkResolver(ctx),
		set_resolver = function(resolver)
			rawset(ctx.shared, "resolver", resolver)
		end,
		get_resolver = function()
			return rawget(ctx.shared, "resolver")
		end,
		set_creator = function(creator)
			rawset(ctx.shared, "creator", creator)
		end,
		get_creator = function()
			return rawget(ctx.shared, "creator")
		end,
		set_special_call_action = function(action)
			rawset(ctx.shared, "special_call_action", action)
		end,
		get_special_call_action = function()
			return rawget(ctx.shared, "special_call_action")
		end,
		set_option_passer = function(option_passer)
			rawset(ctx.shared, "option_passer", option_passer)
		end,
		get_option_passer = function()
			return rawget(ctx.shared, "option_passer")
		end,
		set_secrets = function(SECRET, REPLY)
			if type(SECRET) ~= "table" or type(REPLY) ~= "table" then
				error("both SECRET and REPLY must be tables!")
			end
			rawset(ctx.shared, "SECRET", SECRET)
			rawset(ctx.shared, "REPLY", REPLY)
		end,
		set_meta = function(k, val)
			if k == "__index" then
				error("meta-value: `" .. k .. "` is internal to this library and cannot be set!")
			elseif k == "__metatable" then
				error("meta-value: `" .. k .. "` for the root object should be set via getmetatable directly!")
			else
				rawset(ctx.meta, k, val)
			end
		end,
		get_meta = function(k)
			return rawget(ctx.meta, k)
		end,
		set_child_meta = function(k, val)
			if k == "__index" or k == "__call" then
				error("meta-value: `" .. k .. "` is internal to this library and cannot be set!")
			else
				rawset(ctx.shared.extra_child_mt or {}, k, val)
			end
		end,
		get_extra_child_meta = function(k)
			return rawget(ctx.shared.extra_child_mt or {}, k)
		end,
	}
end
local function mkModuleTable(full_parent, parent_ctx, name, message, from_call, ...)
	parent_ctx = parent_ctx or {}
	local ctx = {
		name = name,
		args = {},
		shared = parent_ctx.shared or {
			extra_child_mt = {
				__newindex = __newindex,
			},
			SECRET = DEFAULT_SECRET,
			REPLY = DEFAULT_REPLY,
			resolver = default_resolver,
			creator = function(...) end,
			option_passer = default_option_passer,
		},
		parent = full_parent,
		cache = {},
		message = message,
		from_call = from_call or false,
	}
	if name == nil then
		local root_opts = mkRootOpts(ctx)
		ctx.meta = {
			__newindex = __newindex,
			__index = function(self, cmd)
				if cmd == nil then
					local new, opts = mkModuleTable();
					(ctx.shared.creator or function(...) end)(new, opts, self)
					return new
				elseif cmd == ctx.shared.SECRET then
					return nil
				else
					return mkModuleTable(self, ctx, cmd, message, false)
				end
			end,
			__metatable = {
				set_creator = root_opts.set_creator,
			},
		}
		return setmetatable({}, ctx.meta), root_opts
	else
		for i = 1, select("#", ...) do
			local v = select(i, ...)
			ctx.args[i] = v
		end
		local parent_meta_meta = parent_ctx.meta.__metatable or {}
		parent_ctx.meta.__metatable = parent_meta_meta
		local opts, msg = (ctx.shared.option_passer or default_option_passer)(parent_meta_meta, clean_ctx(ctx))
		ctx.meta = recUpdate({ __metatable = {} }, ctx.shared.extra_child_mt or {}, {
			__call = function(self, ...)
				if ctx.from_call then
					local action = ctx.shared.special_call_action
					if action then
						local SKIP = {}
						local got = pack(action(SKIP, self, ...))
						if got[1] ~= SKIP then
							return unpack_(got, 1, got.n)
						end
					end
					return mkModuleTable(self, ctx, ctx.name, msg, true, ...)
				else
					return mkModuleTable(ctx.parent, ctx, ctx.name, msg, true, ...)
				end
			end,
			__index = function(self, cmd)
				if cmd == nil then
					return (ctx.shared.resolver or default_resolver)(self, mkResolver(ctx))
				elseif cmd == ctx.shared.SECRET then
					return { ctx = ctx, SECRET = ctx.shared.REPLY }
				end
				return mkModuleTable(self, ctx, cmd, msg, false)
			end,
			__metatable = opts,
		}, { __metatable = {} })
		return setmetatable({}, ctx.meta)
	end
end

local function create_helper(creator)
	if creator then
		local root, opts = mkModuleTable()
		local function create(n, ro, p)
			ro.set_creator(create)
			getmetatable(n).set_creator = nil
			creator(n, ro, p)
		end
		opts.set_creator(create)
		return root[nil]
	else
		return (mkModuleTable())
	end
end

---@type Piper.Module
return setmetatable({
	newindex = newindex,
	piper = create_helper,
}, {
	__call = function(_, creator)
		return create_helper(creator)
	end,
})
