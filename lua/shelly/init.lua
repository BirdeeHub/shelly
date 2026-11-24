---The table returned by `require("shelly")`. Fields are loaded on first access and cached.
---@class Shelly
---a configured Piper root for shell commands
---@field sh Shelly.Sh.Root

local MP = ...
local base = (MP or "shelly"):gsub("%.init$", "") .. "."
---@type Shelly
return setmetatable({}, {
	__index = function(self, k)
		local mod = require(base .. k)
		rawset(self, k, mod)
		return mod
	end,
})
