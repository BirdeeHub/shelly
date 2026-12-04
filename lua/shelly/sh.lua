---Options understood by the sh backend. Unknown keys are allowed for user settings.
---@class Shelly.Sh.Options
---shell arguments are escaped unless explicitly false
---@field escape? boolean
---environment values are escaped unless explicitly false
---@field escape_env? boolean
---redirections appended in order, e.g. "2>&1"; reset for each command
---@field redirects? string[]
---environment variables inherited by children
---@field env? table<string, any>
---renderer for table arguments used as flags
---@field render_table_arg? Shelly.Sh.RenderTableArg
---@field [any] any

---@alias Shelly.Sh.RenderTableArg fun(key: any, value: any, opts: Shelly.Sh.Options): string?

---The result cached on a resolved command. Custom result field names add fields.
---@class Shelly.Sh.Result
---@field output string
---@field exitcode integer
---@field signal integer
---@field [any] any

---@alias Shelly.Sh.RunCmd fun(get_command: fun(): string, self: Shelly.Sh.Command | Piper.CommandCalled, resolve: Piper.ResolveChecker): Shelly.Sh.Result

---The limited root options handed to decorators when a root is cloned.
---@class Shelly.Sh.DecoratorCapabilities
---@field set_meta fun(key: any, value: any)
---@field get_meta fun(key: any): any
---@field set_child_meta fun(key: any, value: any)
---@field get_extra_child_meta fun(key: any): any

---@alias Shelly.Sh.Decorator fun(new: Shelly.Sh.Root, capabilities: Shelly.Sh.DecoratorCapabilities, parent: Shelly.Sh.Root)

---The exposed metatable of a configured sh root after its creator has run.
---@class Shelly.Sh.RootMeta
---default options inherited by commands
---@field opts Shelly.Sh.Options
---the function that executes resolved commands; replace it to change backend
---@field run_cmd Shelly.Sh.RunCmd
---named decorators applied when a root is cloned
---@field decorators table<any, Shelly.Sh.Decorator>
---result field names readable by calling a command
---@field resolved_field_names string[]
---@field [any] any

---The exposed metatable of an sh command.
---@class Shelly.Sh.CommandMeta
---live options of this command
---@field opts Shelly.Sh.Options
---cached result of the most recent resolution, if any
---@field result? Shelly.Sh.Result
---@field [any] any

---Pending sh command (from_call == false). Calling it builds a called command.
---@class Shelly.Sh.Pending : Piper.Command
---@field [any] Shelly.Sh.Pending
---@operator call: Shelly.Sh.Command

---Called sh command. A second call configures it or reads its result.
---@class Shelly.Sh.Command : Piper.CommandCalled
---@field [any] Shelly.Sh.Pending
---@operator call: ...any
---@operator concat(any): string

---The configured root returned by `require("shelly").sh()`.
---@class Shelly.Sh.Root : Piper.Root
---@field [any] Shelly.Sh.Pending
---@operator call: ...any

local is_5_2_plus = (function()
	local major, minor = _VERSION:match("Lua (%d+)%.(%d+)")
	major, minor = tonumber(major), tonumber(minor)
	return major > 5 or (major == 5 and minor >= 2)
end)()

local function escape_arg(s)
	local str = tostring(s)
	if str:match("^[%w]+-[%w]+$") or str:match("^[%w,._+:@%%/-]+$") == nil then
		return string.format("'%s'", str:gsub("'", "'\\''"))
	else
		return str
	end
end

local function arg_tbl(k, a, opts)
	local escape = opts.escape ~= false
	k = tostring(k)
	k = (#k > 1 and "--" or "-") .. k
	local t = type(a)
	if t == "boolean" and a then
		return k
	elseif t == "number" then
		return k .. "=" .. tostring(a)
	elseif t == "string" then
		return k .. "=" .. ((escape == false) and tostring or escape_arg)(a)
	end
	return nil
end

local function run_cmd(get_command, self, resolve)
	local cmd = get_command()
	if is_5_2_plus then
		local p = io.popen(cmd, "r")
		local output, _, exit, status
		if p then
			output = p:read("*a")
			_, exit, status = p:close()
		end
		return {
			output = output,
			exitcode = exit == "exit" and status or 127,
			signal = exit == "signal" and status or 0,
		}
	else
		local p = io.popen(cmd .. "\necho __EXITCODE__$?", "r")
		local output
		if p then
			output = p:read("*a")
			p:close()
		end
		local exit
		output = (output or ""):gsub("__EXITCODE__(%d*)\r?\n?$", function(code)
			exit = tonumber(code)
			return ""
		end)
		return {
			output = output,
			exitcode = exit or 127,
			signal = (exit and exit > 128) and (exit - 128) or 0,
		}
	end
end

local OPENERS = {
	["{"] = {
		close = "}",
		wrap = function(inner)
			return "{ " .. inner .. " ; }"
		end,
	},
	["("] = {
		close = ")",
		wrap = function(inner)
			return "( " .. inner .. " )"
		end,
	},
	["$("] = {
		close = ")",
		wrap = function(inner)
			return '"$( ' .. inner .. ' )"'
		end,
	},
	["$(*"] = {
		close = ")",
		wrap = function(inner)
			return "$( " .. inner .. " )"
		end,
	},
	[">("] = {
		close = ")",
		wrap = function(inner)
			return ">(" .. inner .. ")"
		end,
	},
	["<("] = {
		close = ")",
		wrap = function(inner)
			return "<(" .. inner .. ")"
		end,
	},
}

local SUBSTITUTIONS = {
	["$("] = true,
	["$(*"] = true,
	[">("] = true,
	["<("] = true,
}

local SEPARATORS = {
	["|"] = true,
	["&&"] = true,
	["||"] = true,
	[";"] = true,
}

local CLOSERS = {
	[")"] = true,
	["}"] = true,
}

local REDIRECTS = {
	["2>&1"] = true,
	["2>/dev/null"] = true,
	[">/dev/null"] = true,
}

local default_resolved_fields = {
	"output",
	"exitcode",
	"signal",
}

local function sorted_keys(t)
	local keys = {}
	for k in pairs(t) do
		table.insert(keys, k)
	end
	table.sort(keys)
	return keys
end

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function append_text(out, text)
	if out == "" then
		return text
	elseif text == "" then
		return out
	elseif out:sub(-1):match("%s") then
		return out .. text
	else
		return out .. " " .. text
	end
end

local function append_sep(out, sep)
	if sep == ";" then
		return out .. " ; "
	else
		return append_text(out, sep)
	end
end

local function collect_context_chain(ctx, resolve)
	local nodes = {}
	while ctx do
		table.insert(nodes, 1, ctx)
		ctx = resolve(ctx.parent)
	end
	return nodes
end

local function collect_chain(value, resolve)
	local ctx = resolve(value)
	if not ctx then
		return nil
	end
	return collect_context_chain(ctx, resolve)
end

local function find_opener(nodes)
	for i, node in ipairs(nodes) do
		if not node.from_call and OPENERS[node.name] then
			return i, OPENERS[node.name]
		end
	end
	return nil
end

local function close_name(close)
	return type(close) == "table" and close.name or close
end

local function indexed_redirects(node)
	local redirects = {}
	local args = node.args
	local n = args and (args.n or 0) or 0
	for i = 1, n do
		local value = args[i]
		if value ~= nil then
			table.insert(redirects, tostring(value))
		end
	end
	local opts = node.meta and node.meta.opts
	local redirect_opts = opts and opts.redirects
	if redirect_opts then
		for _, value in ipairs(redirect_opts) do
			table.insert(redirects, tostring(value))
		end
	end
	return next(redirects) and redirects or nil
end

local function take_indexed_marks(nodes, at)
	local close
	local sep
	local i = at
	while i <= #nodes do
		local node = nodes[i]
		local name = node.name
		if CLOSERS[name] then
			close = close or {}
			table.insert(close, {
				name = name,
				redirects = indexed_redirects(node),
			})
		elseif SEPARATORS[name] then
			sep = name
		else
			break
		end
		if node.from_call then
			local mark = node.cache or {}
			if mark.sep then
				sep = mark.sep
			end
			if mark.close then
				close = close or {}
				for _, value in ipairs(mark.close) do
					table.insert(close, value)
				end
			end
		end
		i = i + 1
	end
	return close, sep, i
end

local render_sequence

local function render_command(ctx, resolve, prefix, sep)
	local opts = ctx.meta.opts or {}
	local escape = opts.escape ~= false
	local name = escape and escape_arg(ctx.name) or tostring(ctx.name)
	sep = sep or "|"

	local inputs = {}
	if prefix then
		table.insert(inputs, prefix)
	end
	local args = {}
	for i = 1, ctx.args.n do
		local value = ctx.args[i]
		if value ~= nil then
			local nodes = collect_chain(value, resolve)
			if nodes then
				local opener_index = find_opener(nodes)
				if opener_index and SUBSTITUTIONS[nodes[opener_index].name] then
					table.insert(args, (render_sequence(nodes, opener_index, nil, resolve)))
				else
					table.insert(inputs, (render_sequence(nodes, 1, nil, resolve)))
				end
			elseif type(value) == "string" and escape then
				table.insert(args, escape_arg(value))
			elseif type(value) == "table" then
				local flags = {}
				for _, k in ipairs(sorted_keys(value)) do
					local flag = (opts.render_table_arg or arg_tbl)(k, value[k], opts)
					if flag then
						table.insert(flags, flag)
					end
				end
				table.insert(args, table.concat(flags, " "))
			else
				table.insert(args, tostring(value))
			end
		end
	end

	local command = name
	if #args > 0 then
		command = command .. " " .. table.concat(args, " ")
	end

	local redirects = opts.redirects or {}
	if next(redirects) then
		local rendered = {}
		for _, redirect in ipairs(redirects) do
			table.insert(rendered, tostring(redirect))
		end
		command = command .. " " .. table.concat(rendered, " ")
	end

	local env = opts.env or {}
	if next(env) then
		local escape_env = opts.escape_env ~= false
		local rendered = {}
		for _, var in ipairs(sorted_keys(env)) do
			table.insert(rendered, tostring(var) .. "=" .. ((escape_env and escape_arg or tostring)(env[var])))
		end
		command = table.concat(rendered, " ") .. " " .. command
	end

	if #inputs > 1 then
		command = "{ " .. table.concat(inputs, " ; ") .. " ; } " .. sep .. " " .. command
	elseif #inputs == 1 then
		command = inputs[1] .. " " .. sep .. " " .. command
	end

	return command
end

render_sequence = function(nodes, start, expected_close, resolve)
	local out = ""
	local pending_sep
	local i = start or 1

	local function flush_sep()
		if pending_sep then
			out = append_sep(out, pending_sep)
			pending_sep = nil
		end
	end

	while i <= #nodes do
		local node = nodes[i]

		if not node.from_call and OPENERS[node.name] then
			flush_sep()
			local opener = OPENERS[node.name]
			local inner, next_i, inner_sep, closers = render_sequence(nodes, i + 1, opener.close, resolve)
			if not closers then
				error("Shelly syntax error: missing `" .. opener.close .. "`")
			end
			local close = table.remove(closers, 1)
			local name = close_name(close)
			if name ~= opener.close then
				error("Shelly syntax error: expected `" .. opener.close .. "`, got `" .. name .. "`")
			end
			local wrapped = opener.wrap(inner)
			if type(close) == "table" and close.redirects then
				wrapped = append_text(wrapped, table.concat(close.redirects, " "))
			end
			out = append_text(out, wrapped)
			i = next_i
			if closers and #closers > 0 then
				return trim(out), i, inner_sep, closers
			end
			if inner_sep then
				pending_sep = inner_sep
			elseif i <= #nodes then
				pending_sep = "|"
			end
		else
			if SEPARATORS[node.name] or CLOSERS[node.name] or REDIRECTS[node.name] then
				error(
					"Shelly syntax error: `"
						.. tostring(node.name)
						.. "` is not valid in this context!"
						.. "Try providing it as a second call, or only indexing it after a command."
				)
			end
			local prefix = pending_sep and out or nil
			local rendered = render_command(node, resolve, prefix, pending_sep or "|")
			out = prefix and rendered or append_text(out, rendered)
			pending_sep = nil
			local mark = node.cache or {}
			local sep = mark.sep
			local close = mark.close
			local indexed_close, indexed_sep, next_i = take_indexed_marks(nodes, i + 1)
			if indexed_close then
				local combined = {}
				for _, value in ipairs(close or {}) do
					table.insert(combined, value)
				end
				for _, value in ipairs(indexed_close) do
					table.insert(combined, value)
				end
				close = combined
			end
			if indexed_sep then
				sep = indexed_sep
			end
			i = next_i

			if close then
				if not expected_close then
					error("Shelly syntax error: unexpected `" .. close_name(close[1]) .. "`")
				end
				local remaining = {}
				for idx, value in ipairs(close) do
					remaining[idx] = value
				end
				return trim(out), i, sep, remaining
			end

			if sep then
				pending_sep = sep
			elseif i <= #nodes then
				pending_sep = "|"
			end
		end
	end

	if expected_close then
		error("Shelly syntax error: missing `" .. expected_close .. "`")
	end
	return trim(out), i, nil
end

local function mkResolver(settings)
	return function(self, resolve)
		local ctx = resolve(self)
		local function get_command()
			return (render_sequence(collect_context_chain(ctx, resolve), 1, nil, resolve))
		end
		local final = (settings.run_cmd or run_cmd)(get_command, self, resolve)
		ctx.meta.result = final
		return final
	end
end

local function option_passer(parent_meta)
	local parent_opts = parent_meta.opts or {}
	local opts = {}
	for k, v in pairs(parent_opts) do
		if k ~= "env" and k ~= "redirects" then
			opts[k] = v
		end
	end
	opts.env = {}
	for k, v in pairs(parent_opts.env or {}) do
		opts.env[k] = v
	end
	opts.redirects = {}
	return { opts = opts }
end

local function apply_env(opts, env)
	local target = opts.env or {}
	for k, v in pairs(env) do
		target[k] = v
	end
	opts.env = target
end

local function get_result(self, name)
	local mt = getmetatable(self)
	local result = mt.result
	if not result then
		result = self[nil]
		mt.result = result
	end
	return result and result[name]
end

local function mkSpecialCallAction(settings, resolve)
	local function mark(self, key, value)
		local ctx = resolve(self)
		ctx.cache[key] = value
		ctx.meta.result = nil
	end

	local function append_mark(self, key, value)
		local ctx = resolve(self)
		local cache = ctx.cache
		cache[key] = cache[key] or {}
		table.insert(cache[key], value)
		ctx.meta.result = nil
	end

	return function(SKIP, self, value)
		local mt = getmetatable(self)
		if value then
			if type(value) == "function" then
				value(mt.opts)
				mt.result = nil
			elseif type(value) == "table" then
				apply_env(mt.opts, value)
				mt.result = nil
			elseif type(value) == "string" then
				if SEPARATORS[value] then
					mark(self, "sep", value)
				elseif CLOSERS[value] then
					append_mark(self, "close", value)
				elseif REDIRECTS[value] then
					mt.opts.redirects = mt.opts.redirects or {}
					table.insert(mt.opts.redirects, value)
					mt.result = nil
				elseif value == "clear" then
					mt.result = nil
				else
					for _, name in ipairs(settings.resolved_field_names or default_resolved_fields) do
						if value == name then
							return get_result(self, name)
						end
					end
					error("Shelly syntax error: unknown call option `" .. value .. "`")
				end
			else
				error("Shelly syntax error: unsupported call option")
			end
		end
		return self
	end
end

local function root_call(self, first, ...)
	local mt = getmetatable(self)
	local n = select("#", ...)
	local ftype = type(first)
	if n == 0 then
		if first == nil then
			return self[nil]
		elseif ftype == "string" then
			return self[first]
		elseif ftype == "function" then
			first(mt.opts)
			return self
		elseif ftype == "table" then
			apply_env(mt.opts, first)
			return self
		end
	elseif n > 0 and ftype == "string" then
		return self[first](...)
	end
	error("Shelly syntax error: root call expects a single argument")
end

local function command_tostring(self)
	local mt = getmetatable(self)
	local result = mt.result
	if not result then
		result = self[nil]
	end
	return trim(tostring(result and result.output or ""))
end

---@type Shelly.Sh.Root
local M = require("piper")()
local SECRET, REPLY = {}, {}
local function creator(new, root_opts, parent)
	local new_mt = getmetatable(new)
	new_mt.set_creator = nil
	local parent_mt = getmetatable(parent)

	new_mt.resolved_field_names = {}
	for _, name in ipairs(parent_mt.resolved_field_names or default_resolved_fields) do
		table.insert(new_mt.resolved_field_names, name)
	end

	new_mt.decorators = {}
	for k, v in pairs(parent_mt.decorators or {}) do
		new_mt.decorators[k] = v
	end

	new_mt.run_cmd = parent_mt.run_cmd or run_cmd
	new_mt.opts = {}

	root_opts.set_secrets(SECRET, REPLY)
	root_opts.set_creator(creator)
	root_opts.set_resolver(mkResolver(new_mt))
	root_opts.set_option_passer(option_passer)
	root_opts.set_special_call_action(mkSpecialCallAction(new_mt, root_opts.resolve))
	root_opts.set_meta("__newindex", root_opts.newindex("opts"))
	root_opts.set_child_meta("__newindex", root_opts.newindex("opts"))
	root_opts.set_child_meta("__tostring", command_tostring)
	root_opts.set_child_meta("__concat", function(a, b)
		return tostring(a) .. tostring(b)
	end)
	root_opts.set_meta("__call", root_call)

	local capabilities = {
		set_meta = root_opts.set_meta,
		get_meta = root_opts.get_meta,
		set_child_meta = root_opts.set_child_meta,
		get_extra_child_meta = root_opts.get_extra_child_meta,
	}
	for _, f in ipairs(new_mt.decorators) do
		f(new, capabilities, parent)
	end
end

getmetatable(M).set_creator(creator)

---@type Shelly.Sh.Root
return M[nil]
