# Shelly

[![Lua][lua-shield]][lua-url]
[![LuaRocks][luarocks-shield]][luarocks-url]

Tiny library for shell scripting with Lua (inspired by [zserge/luash](https://github.com/zserge/luash)).

`luash` got me very excited. But because it applies globally, I could not use it in other things, only on its own.

This library chains just like that one does, but it starts from the module's table, instead of `_G`.

I already wrote a library like this, with similar goals, called [shelua](https://github.com/BirdeeHub/shelua)

It was possible to override the backend of Shelua, such that you could use other things to run the command.

But doing so involved navigating quite a maze of functions. It proved too hard to use.

The solution? Meet Shelly and Piper.

Piper takes care of creating the wonderful pipeline interface.

Shelly configures Piper to run commands.

Shelly has a slightly different set of options than Piper does, but if they do not prove enough for you, you might consider configuring Piper yourself!

## Install

via luarocks: `luarocks install shelly`

[via nix](#for-nix-users)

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
