local MP = ...
local base = (MP or "shelly"):gsub("%.init$", "") .. "."
return setmetatable({}, {
	__index = function(self, k)
		local mod = require(base .. k)
		rawset(self, k, mod)
		return mod
	end,
})
