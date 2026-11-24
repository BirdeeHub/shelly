-- Not actually secret
-- indexing into the table using this key returns the context
-- used to chain them together.
-- Doing it this way prevents name collisions, nobody else would be able to use this table key
-- Unless they intentionally exfiltrated both SECRET and REPLY (which is possible)
-- but at that point just write a new library to be honest.
-- There should be no reason to need these.
-- The alternative to this method is storing all the tables we create and checking if we created that table
-- And while that would work, it has threading implications and the possibility of memory leaks due to self reference and stuff.
local SECRET, REPLY = {}, {}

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

---@param t table
---@param default any
---@vararg any
---@return any
local function tbl_get(t, default, ...)
	local args = { ... }
	local len = #args
	if len == 0 then
		return default
	end
	for i = 1, len do
		if type(t) ~= "table" then
			return default
		end
		t = t[args[i]]
	end
	return t
end

---@param t table
---@param value any
local function setNested(t, value, ...)
	local keys = { ... }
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

-- change settings in metatable.opts by assigning them to table
local function __newindex(self, key, value)
	local meta = getmetatable(self)
	if type(meta.opts) ~= "table" then
		meta.opts = {}
	end
	local options = meta.opts
	if type(key) == "table" and key[1] and #key == 1 then
		key = key[1]
		if type(rawget(options, key)) ~= "table" then
			options[key] = value
		else
			recUpdate(options[key], value)
		end
	elseif type(key) == "table" and #key > 1 then
		setNested(options, value, (unpack or table.unpack)(key))
	else
		options[key] = value
	end
end

local function default_resolver(get_context, MARKER, self, last_result, collectContext)
	return get_context()
end
local function default_creator(new, parent)
	return new
end
local function default_option_passer(opts)
	local new = {}
	for k, v in pairs(opts) do
		new[k] = v
	end
	return new
end

local function cleanContext(ctx, MARKER)
	-- result is intentionally a shared table, as are opts
	-- This is so that resolvers can choose to cache intermediate values
	local opts = tbl_get(ctx, {}, "meta", "__metatable", "opts") or {}
	setNested(ctx, opts, "meta", "__metatable", "opts")
	ctx.result = ctx.result or {}
	local cleaned = {
		MARKER,
		name = ctx.name,
		opts = opts,
		args = {},
		result = ctx.result,
	}

	for i, arg in pairs(ctx.args) do
		if type(arg) == "table" then
			local ok, reply = pcall(function()
				return arg[ctx.shared.SECRET]
			end)

			if ok and type(reply) == "table" and reply.SECRET == ctx.shared.REPLY and type(reply.ctx) == "table" then
				cleaned.args[i] = cleanContext(reply.ctx, MARKER)
			else
				cleaned.args[i] = arg
			end
		else
			cleaned.args[i] = arg
		end
	end

	return cleaned
end

local function mkResolve(ctx)
	return function(self)
		local MARKER = {}
		local function collectContext(result)
			local ok, reply = pcall(function()
				return result[ctx.shared.SECRET] or nil
			end)
			if ok and type(reply) == "table" and reply.SECRET == ctx.shared.REPLY and type(reply.ctx) == "table" then
				return cleanContext(reply.ctx, MARKER)
			else
				return nil
			end
		end
		local ok, result = pcall(ctx.shared.resolver or default_resolver, function()
			return cleanContext(ctx, MARKER)
		end, MARKER, self, ctx.result, collectContext)
		if ok then
			ctx.result = ctx.result or { }
			ctx.result.ok = result
			ctx.result.err = nil
		else
			ctx.result = ctx.result or { }
			ctx.result.ok = nil
			ctx.result.err = result
			error(tostring(result))
		end
		return result
	end
end

local function mkModuleTable(parent, name, ...)
	parent = parent or {}
	local ctx = {
		name = name,
		args = {},
		shared = parent.shared or {
			extra_child_mt = {
				__newindex = __newindex,
			},
			SECRET = SECRET,
			REPLY = REPLY,
			resolver = default_resolver,
			creator = default_creator,
			option_passer = default_option_passer,
		},
		result = {},
	}
	if name == nil then
		ctx.meta = {
			__newindex = __newindex,
			__index = function(_, cmd)
				return function(...)
					return mkModuleTable(ctx, cmd, ...)
				end
			end,
			__metatable = {
				opts = {},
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
				set_option_passer = function(option_passer)
					rawset(ctx.shared, "option_passer", option_passer)
				end,
				get_option_passer = function()
					return rawget(ctx.shared, "option_passer")
				end,
				set_secrets = function(new_SECRET, new_REPLY)
					if type(new_SECRET) ~= "table" or type(new_REPLY) ~= "table" then
						error("SECRET and REPLY passed to set_secrets must be tables")
					end
					rawset(ctx.shared, "SECRET", new_SECRET)
					rawset(ctx.shared, "REPLY", new_REPLY)
				end,
				set_meta = function(k, val)
					if k == "__index" or k == "__metatable" or k == "__unm" then
						error("meta-value: `" .. k .. "` is internal to this library and cannot be set!")
					else
						rawset(ctx.meta, k, val)
					end
				end,
				get_meta = function(k)
					return rawget(ctx.meta, k)
				end,
				set_child_meta = function(k, val)
					if k == "__index" or k == "__metatable" or k == "__unm" then
						error("meta-value: `" .. k .. "` is internal to this library and cannot be set!")
					else
						rawset(ctx.shared.extra_child_mt or {}, k, val)
					end
				end,
				get_extra_child_meta = function(k)
					return rawget(ctx.shared.extra_child_mt or {}, k)
				end,
			},
			__unm = function(self)
				return (ctx.shared.creator or default_creator)(mkModuleTable(), self)
			end,
		}
	else
		for i = 1, select("#", ...) do
			local arg = select(i, ...)
			ctx.args[i] = arg
		end
		local parent_meta_meta = tbl_get(parent, {}, "meta", "__metatable") or {}
		local parent_opts = parent_meta_meta.opts or {}
		local opts = (ctx.shared.option_passer or default_option_passer)(parent_opts)
		ctx.meta = {
			__index = function(_, cmd)
				if cmd == ctx.shared.SECRET then
					return { ctx = ctx, SECRET = ctx.shared.REPLY }
				end
				return function(...)
					return mkModuleTable(ctx, cmd, ...)
				end
			end,
			__unm = mkResolve(ctx),
			__metatable = {
				opts = opts,
			},
		}
		for k, v in pairs(ctx.shared.extra_child_mt or {}) do
			rawset(ctx.meta, k, v)
		end
	end
	return setmetatable({}, ctx.meta)
end

return function(arg)
	if arg == "lib" then
		return {
			newindex = __newindex,
			piper = mkModuleTable(),
		}
	end
	return mkModuleTable()
end
