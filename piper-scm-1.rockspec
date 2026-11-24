local _MODREV, _SPECREV = 'scm', '-1'
rockspec_format = '3.0'
package = "piper"
version = _MODREV .. _SPECREV
local repo_url = "https://github.com/BirdeeHub/shelly"

source = {
   url = repo_url,
}

description = {
   summary = "A composable, extensible pipeline builder for Lua. Make pipelines of anything!",
   homepage = repo_url,
   license = "MIT"
}

dependencies = {
   "lua >= 5.1"
}

build = {
   type = "none",
   install = {
      lua = {
         piper = "lua/piper.lua",
      },
   },
}

test = {
   flags = { "piper" },
}
