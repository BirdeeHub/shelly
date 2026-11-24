# Shelly

[![Lua][lua-shield]][lua-url]
[![LuaRocks][luarocks-shield]][luarocks-url]

```lua
local sh = require('shelly').sh0()
print(
    sh.journalctl "--header" "2>/dev/null"
    : grep "File path: "
    : awk "{print $3}"
    : xargs("du", "-sb")
    : awk "{sum += $1} END {print sum}"
)
```

<details>
<summary>What the above example runs</summary>

```bash
journalctl --header 2>/dev/null \
    | grep 'File path: ' \
    | awk '{print $3}' \
    | xargs du -sb \
    | awk '{sum += $1} END {print sum}'
```

The `sh0` configuration of `piper` offered by Shelly builds the above command and runs it (by default) via `io.popen`. (minus the \ and the newlines of course, those are for readability)

<br>

</details>

Library for shell scripting with Lua (inspired by [zserge/luash](https://github.com/zserge/luash)).

`luash` excited me greatly. But because it applies globally, I could not use it in other things, only on its own.

So I made a fork that localized them to its module, called [Shelua](https://github.com/BirdeeHub/shelua).
It was also possible to override the backend of Shelua, such that you could use other things to run the command.

I had hoped that this would allow different option processing, different command runners, and insertion of custom commands into the chain. And all of these were in fact possible to some degree.

But to do so there were many functions with specific jobs, and resolving the piped command involved needing to track things up a recursive call stack that you don't own.

The solution? Meet Shelly and Piper.

Piper takes care of creating the wonderful pipeline interface.

Piper gives back the whole command tree at resolution time. When you resolve a particular command result, it will also keep track of its last result in that tree.

This means you have full control over how to parse the command names and their arguments from the chain into whatever form is needed to run the command,
and it is even possible to implement intermediate memoization for resolved commands.

Shelly is a collection of configurations to use Piper to run system commands.

The Shelly configurations wrap the Piper library like a shell (although, that is not the reason for the name).

Each Shelly configuration has a slightly different set of options than Piper does, but if they do not prove enough for you, you might consider configuring Piper yourself!

None of the built in Shelly configurations currently make use of Piper's ability to implement fine-grained memoization for resolution.
This is because calling a shell command many times can in fact return different results.

But they will still cache the returned value on the resolved command result and use it for things like when you call `tostring` on it, so that you can check the output and exit code without executing the result twice.

## Install

via luarocks: `luarocks install shelly`

Using nix via the flake. You should prefer to use the overlay to add it to all supported lua package sets for ease of use and build time.

Or just clone this repo and copy the [`lua/sh`](./lua/sh) directory into your project.

Shelly will find Piper using a relative require, so they may be at any path in your project as long as they are together and you load Shelly by calling the require function on the directory.

## Usage
























## License

Code is distributed under the MIT license.

[lua-shield]: https://img.shields.io/badge/lua-%232C2D72.svg?style=for-the-badge&logo=lua&logoColor=white
[lua-url]: https://www.lua.org/
[luarocks-shield]:
https://img.shields.io/luarocks/v/BirdeeHub/lze?logo=lua&color=purple&style=for-the-badge
[luarocks-url]: https://luarocks.org/modules/BirdeeHub/shelly
