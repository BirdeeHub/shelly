# Shelly

[![Lua][lua-shield]][lua-url]
[![LuaRocks][luarocks-shield]][luarocks-url]

A library for shell scripting with Lua (inspired by [zserge/luash](https://github.com/zserge/luash)).

Alongside [Piper](./Piper.md), a library for making lua pipeline DSLs for anything.

```lua
local sh = require('shelly').sh()
print(
    sh.journalctl "--header" "2>/dev/null"
    . grep "File path: "
    . awk "{print $3}"
    . xargs("du", "-sb")
    . awk "{sum += $1} END {print sum}"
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

The `sh` configuration of Piper builds the above command and runs it (by default) via `io.popen`. The `\` and newlines are for readability only.

<br>

</details>

## Why?

[`luash`](https://github.com/zserge/luash) excited me greatly. But because it applies globally, I could not use it in other things, only on its own.

So I made a fork that localized them to its module, called [Shelua](https://github.com/BirdeeHub/shelua).

It was also possible to override the backend of Shelua, such that you could use other things to run the command.
I had hoped that this would allow different option processing, different command runners, and insertion of custom commands into the chain.

And all of these were in fact possible to some degree. I almost finished with a few different backend representations for it.

But the backend representation API was too bad. Passing things along recursive calls you do not own gets difficult,
and it had a lot of functions with confusing arguments or specific shell-related jobs.

I realized that if it was so complicated that even I, the author, didn't want to deal with it, nobody else ever would.

The solution? Meet Shelly and [Piper](./Piper.md).

Piper takes care of creating the pipeline interface.

It gives you easy access to the whole command tree via its resolver, and allows you to define how you would like to provide options to your frontend.

Its resolver scheme is lazy, each call to the resolver gives 1 level of the tree at a time, and includes at each step a place to cache intermediate values on that object or in its associated hidden context if desired.

Shelly is a collection of usages of Piper for running system commands. Currently just 1 with no dependencies to serve as an initial demonstration of the kinds of syntax that can be created.

None of the built-in Shelly configurations use Piper's fine-grained memoization for resolution, because running a shell command many times can return different results. They do cache the final result so reading several result fields does not execute the command again.

# Install

via luarocks: `luarocks install shelly` or for just piper, `luarocks install piper`

Using nix via the flake. You should prefer to use the overlay to add it to all supported lua package sets for ease of use and build time.

Shelly includes Piper. Install Piper separately only if you want Piper without Shelly.

# Usage

The documentation for the underlying [Piper](./Piper.md) library is in its own location [here](./Piper.md).

## shelly.sh

The `sh` configuration builds pipelines of commands and runs the pipeline via `io.popen` (by default). It targets POSIX-ish shells such as `bash`, `zsh`, and `dash`/`sh`.

### Simple usage

`require('shelly').sh` returns the configured root. Calling the root with no arguments returns a private copy; indexing the root with `nil` does the same thing:

```lua
local sh = require('shelly').sh()

print('User:', sh.whoami())
print('Current directory:', sh.pwd())
```

Any command you can run from a shell can be called as a function of the variable you create, in this case called `sh`. Indexing a name also gives you a command object; if you resolve it without calling it, it runs with no arguments.

Nothing is executed until the command is resolved. Resolving happens when you ask for its value or exit code, or implicitly by converting it to a string. `tostring()` trims surrounding whitespace:

```lua
local result = sh.seq(1, 3)

print(result)             -- "1\n2\n3" (whitespace trimmed)
print(result('output'))   -- "1\n2\n3\n" (raw, untrimmed)
print(result('exitcode')) -- 0
print(result('signal'))   -- 0

-- the underlying piper library defines indexing with nil on a child value as the resolve operation.
-- The sh frontend has chosen in the resolver to always resolve when this is called, regardless of previous state.
-- however it does cache the return value on the object, which the other metamethods make use of.
local resolved = result[nil]
print(resolved.output)    -- same as result('output')
print(getmetatable(result).result.output) -- prints the same thing if it was previously resolved and not cleared afterwards
```

The result is cached on the final command object, so reading several fields only runs the command once. `result('clear')` discards the cached result so the next access runs the command again. Changing the settings of a command object via the function call shorthand form also clears this cache.

### Command input and pipelines

Nesting command calls builds a pipeline. Chaining with `.` does the same thing, and Lua lets you omit the parentheses:

```lua
-- $ ls /bin | wc -l
print(sh.wc(sh.ls('/bin'), '-l'))

-- chained syntax
print(sh.ls('/bin').wc('-l'))
-- chained syntax without parens
print(sh.ls '/bin' . wc '-l')
```

Indexed commands are commands too, so a chain of bare names is a pipeline of zero-argument commands:

```lua
-- $ ls | wc -l
print(sh.ls.wc '-l')
```

Commands in a pipeline run as one shell command through a single call to `io.popen`.

A command can also take more than one input. Those inputs are grouped into a single stdin:

```lua
-- $ { seq 1 10 ; seq 20 25 ; } | wc -l
print(sh.wc(sh.seq(1, 10), sh.seq(20, 25), '-l')) -- 16
-- same
print(sh.seq(1, 10).wc(sh.seq(20, 25), '-l')) -- 16
```

### Command arguments

String arguments are escaped for the shell by default, so spaces and quotes do not need special handling. Numbers are passed through as-is:

```lua
-- $ printf %s 'Hello World'
print(sh.printf("%s", "Hello World"))

-- $ seq 1 5
print(sh.seq(1, 5)) -- "1\n2\n3\n4\n5"
```

A table argument becomes command-line flags. Single-character keys get one dash, longer keys get two, and numbers and strings are rendered as `key=value`. Flags whose value is `false` are skipped:

```lua
-- $ wc -l
print(sh.wc(sh.seq(1, 5), { l = true }))

-- $ mycmd --long -n=3 -s='hello world'
print(sh.mycmd({ long = true, n = 3, s = "hello world" }))
```

### Command substitution

Index a command with `"$("` to substitute its output into another command. Close it with a second call `")"`, or with the same string as an index after the command. `"$("` wraps the substitution in double quotes so it stays a single argument; `"$(*"` leaves it unquoted so the shell performs word splitting and globbing:

```lua
-- $ printf '[%s]' "$(seq 1 3)"
print(sh.printf("[%s]", sh["$("].seq(1, 3) ")" ))
print(sh.printf("[%s]", sh["$("].seq(1, 3)[")"]))

-- $ printf '<%s>\n' $(seq 1 3)
print(sh.printf("<%s>\n", sh["$(*"].seq(1, 3) ")" ))
```

### Groups and operators

The openers `"{"` and `"("` start a group. Close a group with a second call (`")"` or `"}"`) or with the same string as an index after the command. A second call or indexed key with `";"`, `"&&"`, `"||"`, or `"|"` sets the separator after that command. Commands that are directly chained without a separator become a pipeline.

```lua
-- $ true && printf %s second
print(sh["true"]["&&"].printf("%s", "second"))

-- $ false || printf %s fallback
print(sh["false"]() "||" .printf("%s", "fallback"))

-- $ printf %s one ; printf %s two
print(sh.printf("%s", "one") ";" .printf("%s", "two"))

-- $ { printf %s one ; printf %s two ; }
print(sh["{"].printf("%s", "one") ";" .printf("%s", "two") "}")

-- $ ( printf %s one && printf %s two )
print(sh["("].printf("%s", "one")["&&"].printf("%s", "two")[")"])
```

Groups can be nested and used as pipeline inputs:

```lua
-- $ { echo start; ( echo a | tr 'a-z' 'A-Z' ) && echo ok || echo fail; } && echo finished "$( echo nested )" ; echo last
print(sh["{"].echo "start" ";" ["("].echo "a" .tr("a-z", "A-Z") ")" "&&" .echo "ok" "||" .echo "fail" "}" "&&" .echo("finished", sh["$("].echo "nested" ")") ";" .echo "last")
```

Separators (`";"`, `"&&"`, `"||"`, `"|"`) and closers (`")"`, `"}"`) can be applied either as second calls or as index keys after a command. When several markers follow a command, they are applied in order, so a later separator overrides an earlier one. Redirects (`"2>&1"`, `"2>/dev/null"`, `">/dev/null"`) remain second-call-only: use `sh.ls("/missing")("2>/dev/null")`, not `sh["2>/dev/null"].ls("/missing")`. A marker before any command, an unknown call string, or a mismatched or missing closer is a syntax error.

An indexed closer is a command of its own. Redirects passed to it, either as call arguments or by later redirect calls, apply to the closed group instead of the command before it. Redirects applied to the command before a called closer stay inside the group.

```lua
-- $ ( printf %s one ; printf %s two ) >/dev/null
print(sh["("].printf("%s", "one") ";" .printf("%s", "two")[")"](">/dev/null"))
```

### Concatenating output

Command outputs can be concatenated with `..` Both sides are converted to strings, and therefore resolved, as needed:

```lua
print(sh.printf("%s", "Hello") .. " " .. sh.printf("%s", "Lua")) -- "Hello Lua"
```

### Exit status, signals, and stderr redirection

`('exitcode')` and `('signal')` read the status of the most recent resolution. A zero exit code means the command succeeded. `('output')` returns the raw, untrimmed output:

```lua
local result = sh.seq(1, 3)
print(result)              -- "1\n2\n3" (trimmed output)
print(result('output'))    -- "1\n2\n3\n" (raw, untrimmed)
print(result 'exitcode')   -- 0
print(result 'signal')     -- 0

local failed = sh.ls '/definitely-not-a-shelly-test-path'
print(failed 'exitcode') -- non-zero
```

The strings `"2>&1"`, `"2>/dev/null"`, and `">/dev/null"` are redirection directives. A second call with one appends it to the generated shell command, clears the cached result, and returns the same command.

```lua
local silent = sh.ls '/definitely-not-a-shelly-test-path' '>/dev/null' '2>&1'
print(silent) -- empty string, because everything was redirected to /dev/null
print(silent 'exitcode' ~= 0) -- true, unless that path somehow exists

-- same as above, with the parentheses
local equivalent = sh.ls('/definitely-not-a-shelly-test-path')('>/dev/null')('2>&1')
print(equivalent)
print(equivalent 'exitcode' ~= 0)
```

The order of redirects matters: they append to `opts.redirects`. To insert one retroactively, use a callback

```lua
local merged = sh.ls '/definitely-not-a-shelly-test-path' '2>&1'
print(merged '>/dev/null') -- includes the error message, because 2 is pointing at where 1 was pointing, and only 1 is pointing to null
local merged_try2 = sh.ls '/definitely-not-a-shelly-test-path' '2>&1'
merged_try2(function(opts) table.insert(opts.redirects, 1, '>/dev/null') end)
print(#tostring(merged_try2) == 0) -- now there is no output, we redirected 1 to null, then pointed 2 at where 1 is now pointing
```

Because `io.popen` only reports exit status from Lua 5.2 onwards, older Lua versions get a `\necho __EXITCODE__$?` suffix appended to the command, which is parsed back out when the command finishes.

### Options and settings

Command objects, and the parent `sh` table, accept options. You can pass them as a table, as a callback that receives the options table, or by assigning them directly:

```lua
-- environment variables via a table
print(sh.printenv('MY_VAR')({ MY_VAR = "hello world" }))

-- via a callback
print(sh.printenv('MY_VAR')(function(opts)
    opts.env = { MY_VAR = "from callback" }
end))

-- via assignment
local cmd = sh.printenv('MY_VAR')
cmd.env = { MY_VAR = "from assignment" }

-- a nested assignment sets one individual variable
cmd[{ "env", "MY_VAR" }] = "nested assignment without bothering the rest of the table"

-- a single-key table assignment deep-merges into the existing table
cmd[{ "env" }] = { MY_VAR = "additional variable" }
```

`escape` and `escape_env` control whether arguments and environment values are shell-escaped. They are on by default; turning them off passes them through verbatim, which is useful when you deliberately want shell expansion:

```lua
print(sh.printenv('MY_VAR') { MY_VAR = "$PATH" }) -- literal "$PATH"
print(sh.printenv('MY_VAR') { MY_VAR = "$PATH" } (function(opts)
    opts.escape_env = false
end)) -- expanded PATH
```

`render_table_arg` customizes how table arguments become flags:

```lua
local custom = sh.printf("%s\n", { text = "custom" })
custom(function(opts)
    opts.render_table_arg = function(key, value)
        return tostring(value)
    end
end)
print(custom) -- custom
```

Note that in the `sh` configuration, env applies to ONLY the command being ran, not its arguments.

```lua
-- export 'MY_VAR=hello' ; MY_VAR="$PATH" echo "$MY_VAR"
print(sh.export "MY_VAR=hello" ";" .echo '"$MY_VAR"' { MY_VAR = '"$PATH"' } (function(opts)
    opts.escape_env = false
    opts.escape = false
end)) -- prints hello
```

### Partial commands and tricky names

```lua
local truecmd = sh('true')         -- "true" is a Lua keyword
local chrome = sh['google-chrome'] -- indexing also works for tricky names
local seq3 = sh('seq', 1, 3)       -- same as sh.seq(1, 3)

print(truecmd)
print(seq3.wc('-l'))
```

### Inspecting or replacing command execution

`getmetatable(sh).run_cmd` executes a resolved command. Replace it to see the generated shell command instead of running it, or to supply your own execution backend. It receives `get_command`, a zero-argument function that lazily renders the command string, plus the [Piper](./Piper.md) resolver's own `self` and `resolve` arguments.

Call `get_command()` if you want the command prerendered, or ignore it and use `resolve(self)` to render the command yourself.
The default returns a table with `output`, `exitcode`, and `signal` fields.

`output` is used by `__tostring` and `__concat`, so a custom `run_cmd` should return an `output` field.

```lua
local gensh = require('shelly').sh()
local gen_mt = getmetatable(gensh)
gen_mt.run_cmd = function(get_command, self, resolve)
    return { output = get_command(), exitcode = 0, signal = 0 }
end
gen_mt.resolved_field_names = { "output" }

print(gensh.printf("%s", "x", { l = true })) -- printf %s x -l
print(gensh.printf("%s", "x")({ FOO = "bar" })) -- FOO=bar printf %s x
print(gensh.printf("%s", "a") "&&" .printf("%s", "b")) -- printf %s a && printf %s b
print(gensh["{"].printf("%s", "a") ";" .printf("%s", "b") "}") -- { printf %s a; printf %s b; }
```

### Custom result fields

Calling a command with `"output"`, `"exitcode"`, or `"signal"` reads that field from its cached result, or resolves it.

`resolved_field_names` on a root's metatable replaces that list, so a custom `run_cmd` can expose extra result fields through the same call syntax.

```lua
local custom = require('shelly').sh()
getmetatable(custom).run_cmd = function()
    return { output = "x", exitcode = 0, signal = 0, shell = "/bin/sh" }
end
getmetatable(custom).resolved_field_names = {
    "output", "exitcode", "signal", "shell",
}

local cmd = custom.printf("%s", "x")
print(cmd("shell")) -- /bin/sh
```

Names should match keys in the result table. Leaving a name out disables it as a call accessor, while `cmd[nil]` and `tostring(cmd)` keep working, assuming an `output` field was still returned by `run_cmd`. Cloning with `root[nil]` copies the current list. Special call strings such as `"clear"`, separators, closers, and redirects take precedence over this list.

## License

Code is distributed under the MIT license.

[lua-shield]: https://img.shields.io/badge/lua-%232C2D72.svg?style=for-the-badge&logo=lua&logoColor=white
[lua-url]: https://www.lua.org/
[luarocks-shield]:
https://img.shields.io/luarocks/v/BirdeeHub/shelly?logo=lua&color=purple&style=for-the-badge
[luarocks-url]: https://luarocks.org/modules/BirdeeHub/shelly
