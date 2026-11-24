#!/usr/bin/env lua
local cfg = string.gmatch(package.config, "(%S+)")
local dirsep, pathsep, pathmark = cfg() or "/", cfg() or ";", cfg() or "?"
local dircat = function(...)
	return table.concat({ ... }, dirsep)
end
local pathcat = function(...)
	return table.concat({ ... }, pathsep)
end
local function cwd()
	local sep = dirsep
	local info = debug.getinfo(1, "S")
	local source = info.source
	if source:sub(1, 1) == "@" then
		local realpath = ((vim or {}).uv or (vim or {}).loop or {}).fs_realpath
		local path = source:sub(2)
		path = realpath and realpath(path) or path
		local dir, file = path:match("^(.*[" .. sep .. "])([^" .. sep .. "]+)$")
		return dir or ("." .. sep), file
	end
	return "." .. sep, nil
end
local here = cwd()
local test_dir = here .. "tests" .. dirsep
package.path = pathcat(
	dircat(here .. "lua", pathmark .. ".lua"),
	dircat(here .. "lua", pathmark, "init.lua"),
	dircat(test_dir .. "gambiarra", pathmark .. ".lua"),
	package.path
)

local arg1 = tostring(arg[1])

if arg1 == "example" then
	local test = require("gambiarra")
	local file = "example.lua"
	local success, msg = pcall(loadfile or load, test_dir .. file)
	if success then
		---@cast msg function
		success, msg = pcall(msg, test, test_dir .. file)
	end
	test.await(function(self)
		self.report()
		if (self.tests_failed or 0) > 0 then
			os.exit(1)
		else
			os.exit(0)
		end
	end)
	if not success then
		error(msg)
	end
else
	local test = require("gambiarra")

	local files = test.read_dir(test_dir, function(filename)
		if arg1 == "piper" then
			return filename:match("piper_test%.lua$")
		else
			return filename:match("_test%.lua$")
		end
	end)
	for _, file in ipairs(files) do
		local success, msg = pcall(loadfile or load, test_dir .. file)
		if success then
			---@cast msg function
			success, msg = pcall(msg, test, test_dir .. file)
		end
		io.write(
			"\n "
				.. test.icons._end
				.. " "
				.. file
				.. " "
				.. (success and test.icons.pass or test.icons.fail)
				.. (msg and " : " .. tostring(msg) or "")
				.. "\n"
		)
	end

	test.await(function(self)
		self.report()
		if (self.tests_failed or 0) > 0 then
			os.exit(1)
		else
			os.exit(0)
		end
	end)
end
