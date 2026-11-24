local _MODREV, _SPECREV = 'scm', '-1'
rockspec_format = '3.0'
package = "shelly"
version = _MODREV .. _SPECREV
local repo_url = "https://github.com/BirdeeHub/"..package

source = {
   url = repo_url,
}

description = {
   summary = "A composable Unix shell interface for Lua. Build pipelines and run commands using native Lua syntax.",
   homepage = repo_url,
   license = "MIT"
}

dependencies = {
   "lua >= 5.1"
}

build = {
   type = "builtin",
}
