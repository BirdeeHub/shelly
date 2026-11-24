local is_5_2_plus = (function()
	local major, minor = _VERSION:match("Lua (%d+)%.(%d+)")
	major, minor = tonumber(major), tonumber(minor)
	return major > 5 or (major == 5 and minor >= 2)
end)()

local function escape_arg(arg)
	local str = tostring(arg)
	if str:match("^[%w,._+:@%%/-]+$") == nil then
		return string.format("'%s'", str:gsub("'", "'\\''"))
	else
		return str
	end
end
local function arg_tbl(k, a, escape)
	k = (#k > 1 and "--" or "-") .. k
	if type(a) == "boolean" and a then
		return k
	end
	if type(a) == "string" then
		return k .. "=" .. ((escape == false) and tostring or escape_arg)(a)
	end
	if type(a) == "number" then
		return k .. "=" .. tostring(a)
	end
	return nil
end

local function run_cmd(build_command, ctx, _, _, _)
	local cmd = build_command(ctx)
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

local function mkResolver(runner)
	return function(ctx_fn, MARKER, self, last_result, collectContext)
		local function recbuild(cmd)
			if type(cmd) == "function" then
				cmd = cmd()
			end
			local inputs = {}
			local keys = {}
			local args = {}
			local name = cmd.name
			local escape = (cmd.opts or {}).escape ~= false
			local redirects = (cmd.opts or {}).redirects or {}
			for i, arg in pairs(cmd.args) do
				if
					type(arg) == "table"
					and arg[1] == MARKER
					and (arg.opts or {}).subshell ~= true
					and (arg.opts or {}).subshell ~= "expand"
				then
					table.insert(inputs, arg)
				else
					table.insert(keys, i)
				end
			end
			for _, i in ipairs(keys) do
				table.insert(args, cmd.args[i])
			end
			for k, arg in ipairs(args) do
				if type(arg) == "string" and escape then
					args[k] = escape_arg(arg)
				elseif type(arg) == "table" then
					if arg[1] == MARKER and (arg.opts or {}).subshell == true then
						args[k] = '"$(' .. recbuild(arg) .. ')"'
					elseif arg[1] == MARKER and (arg.opts or {}).subshell == "expand" then
						args[k] = "$(" .. recbuild(arg) .. ")"
					else
						local flags = {}
						for n, v in pairs(arg) do
							table.insert(flags, arg_tbl(n, v, escape))
						end
						args[k] = table.concat(flags, " ")
					end
				end
			end
			if escape then
				name = escape_arg(name)
			end
			local command = name .. " " .. table.concat(args, " ")
			for i, input in ipairs(inputs) do
				inputs[i] = recbuild(input)
			end
			if #inputs > 1 then
				command = "{ " .. table.concat(inputs, "; ") .. "; } | " .. command
			elseif #inputs == 1 then
				command = inputs[1] .. " | " .. command
			end
			if next(redirects) then
				command = command .. " " .. table.concat(redirects, " ")
			end
			return command
		end
		local final = (runner.run_cmd or run_cmd)(recbuild, ctx_fn, MARKER, last_result, collectContext)
		getmetatable(self).result = final
		return final
	end
end

local MP = ...
local M = require((MP or "sh") .. ".piper")()
do
	local SECRET, REPLY = {}, {}
	local function creator(new, parent)
		local new_mt = getmetatable(new)
		local parent_mt = getmetatable(parent)
		new_mt.decorators = parent_mt.decorators or {}
		new_mt.run_cmd = parent_mt.run_cmd or run_cmd
		new_mt.set_secrets(SECRET, REPLY)
		new_mt.set_secrets = nil
		new_mt.set_creator(creator)
		new_mt.set_creator = nil
		new_mt.get_creator = nil
		new_mt.set_resolver(mkResolver(new_mt))
		new_mt.set_resolver = nil
		new_mt.get_resolver = nil
		new_mt.set_option_passer(function(opts)
			local res = {}
			for k, v in pairs(opts) do
				if k ~= "redirects" then
					res[k] = v
				end
			end
			return res
		end)
		new_mt.set_child_meta("__tostring", function(self)
			local res = getmetatable(self).result
			if res then
				return res.output:match("^%s*(.-)%s*$")
			end
			return (-self).output:match("^%s*(.-)%s*$")
		end)
		new_mt.set_child_meta("__concat", function(a, b)
			return tostring(a) .. tostring(b)
		end)
		new_mt.set_child_meta("__call", function(self, arg)
			if type(arg) == "string" then
				if arg == "$()" then
					self.subshell = true
				elseif arg == "$()*" then
					self.subshell = "expand"
				elseif arg == "2>&1" or arg == "2>/dev/null" or arg == ">/dev/null" then
					local opts = getmetatable(self).opts
					opts.redirects = opts.redirects or {}
					table.insert(opts.redirects, arg)
				elseif arg == "clear" then
					getmetatable(self).result = nil
				elseif arg == "exitcode" then
					local res = getmetatable(self).result
					if res then
						return res.exitcode
					else
						return (-self).exitcode
					end
				elseif arg == "signal" then
					local res = getmetatable(self).result
					if res then
						return res.signal
					else
						return (-self).signal
					end
				elseif arg == "output" then
					local res = getmetatable(self).result
					if res then
						return res.output
					else
						return (-self).output
					end
				end
			end
			return self
		end)
		new_mt.set_meta("__call", function(self, opts, ...)
			return self
		end)
		for _, f in ipairs(new_mt.decorators or {}) do
			f(new, parent)
		end
		new_mt.set_option_passer = nil
		new_mt.get_option_passer = nil
		new_mt.set_meta = nil
		new_mt.get_meta = nil
		new_mt.set_child_meta = nil
		new_mt.get_extra_child_meta = nil
		return new
	end
	getmetatable(M).set_creator(creator)
end
return -M
