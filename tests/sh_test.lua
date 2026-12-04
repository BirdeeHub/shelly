local define, test_dir = ...
local sh = require("shelly").sh()

define("root configuration is hidden", function()
	ok(getmetatable(sh).set_creator == nil, "configured sh roots do not expose set_creator")
	ok(getmetatable(sh[nil]).set_creator == nil, "cloned sh roots keep set_creator hidden")
end)

define("decorator arguments", function()
	local root = require("shelly").sh[nil]
	local seen_new, seen_capabilities, seen_parent
	table.insert(getmetatable(root).decorators, function(new, capabilities, parent)
		seen_new, seen_capabilities, seen_parent = new, capabilities, parent
	end)

	local clone = root[nil]

	ok(seen_new == clone, "decorators receive the new root first")
	ok(type(seen_capabilities) == "table", "decorators receive capabilities second")
	ok(seen_parent == root, "decorators receive the parent root third")
	ok(type(seen_capabilities.set_meta) == "function", "capabilities expose set_meta")
	ok(type(seen_capabilities.get_meta) == "function", "capabilities expose get_meta")
	ok(type(seen_capabilities.set_child_meta) == "function", "capabilities expose set_child_meta")
	ok(
		type(seen_capabilities.get_extra_child_meta) == "function",
		"capabilities expose get_extra_child_meta"
	)
	ok(seen_capabilities.set_resolver == nil, "capabilities are limited to the exposed settings")
end)

define("decorators configure clones through capabilities", function()
	local root = require("shelly").sh[nil]
	table.insert(getmetatable(root).decorators, function(_, capabilities)
		capabilities.set_meta("__tostring", function()
			return "decorated root"
		end)
	end)

	local clone = root[nil]
	ok(tostring(clone) == "decorated root", "a decorator can install a root metamethod through capabilities")
end)

define("command output", function()
	ok(tostring(sh.seq(1, 5)) == "1\n2\n3\n4\n5", "seq 1 5")

	ok(tostring(sh.printf("%s", "Hello World")) == "Hello World", "printf with a string argument")

	ok(tostring(sh.printf("%s", "it's working")) == "it's working", "arguments containing apostrophes")

	ok(
		tostring(sh.tr(sh.printf("%s", "hello world"), "[:lower:]", "[:upper:]")) == "HELLO WORLD",
		"tr transforms piped input"
	)
end)

define("command arguments", function()
	ok(tostring(sh.seq(1, 10)) == "1\n2\n3\n4\n5\n6\n7\n8\n9\n10", "numeric arguments")

	ok(tostring(sh.printf("%s %s", "Hello", "Lua")) == "Hello Lua", "multiple arguments")

	ok(tostring(sh.wc(sh.seq(1, 5), { l = true })) == "5", "table arguments become command flags")

	ok(
		tostring(sh.cut(sh.printf("%s\n", "alpha:one", "beta:two"), "-d:", "-f1")) == "alpha\nbeta",
		"multiple command options"
	)
end)

define("argument list iteration", function()
	local generator = require("shelly").sh[nil]
	getmetatable(generator).run_cmd = function(get_command)
		return { output = get_command(), exitcode = 0, signal = 0 }
	end

	ok(tostring(generator.echo("a", "b", "c")) == "echo a b c", "argument count metadata is not rendered")
	ok(tostring(generator.echo()) == "echo", "commands without arguments render normally")
	ok(tostring(generator.echo("a", nil, "c")) == "echo a c", "holes are skipped without losing later arguments")
end)

define("redirect scope with indexed closers", function()
	local generator = require("shelly").sh[nil]
	getmetatable(generator).run_cmd = function(get_command)
		return { output = get_command(), exitcode = 0, signal = 0 }
	end

	ok(
		tostring(generator["("].echo("last")(">/dev/null")(")")) == "( echo last >/dev/null )",
		"redirects on the command before a called closer stay inside the group"
	)
	ok(
		tostring(generator["("].echo("last")(")")(">/dev/null")) == "( echo last >/dev/null )",
		"redirects on the command after a called closer stay inside the group"
	)
	ok(
		tostring(generator["("].echo("last")[")"](">/dev/null")) == "( echo last ) >/dev/null",
		"arguments to an indexed closer redirect the closed group"
	)
	ok(
		tostring(generator["("].echo("last")[")"](">/dev/null")("2>&1"))
			== "( echo last ) >/dev/null 2>&1",
		"indexed closer arguments and special call redirects stay ordered"
	)
	ok(
		tostring(generator["("]["("].echo("last")[")"](">/dev/null")[")"]("2>&1"))
			== "( ( echo last ) >/dev/null ) 2>&1",
		"nested indexed closers redirect their own groups"
	)
end)

define("command pipelines", function()
	ok(tostring(sh.wc(sh.seq(1, 10), "-l")) == "10", "nested pipeline")

	ok(tostring(sh.seq(1, 10):wc("-l")) == "20", "chained pipeline with the colon receiver as an input")

	ok(tostring(sh.wc(sh.seq(1, 10), sh.seq(20, 25), "-l")) == "16", "multiple pipeline inputs")

	ok(tostring(sh.seq(1, 10).wc(sh.seq(20, 25), "-l")) == "16", "chained command with an extra input")

	ok(tostring(sh.seq(1, 10):wc(sh.seq(20, 25), "-l")) == "26", "colon chained command with an extra input")

	ok(
		tostring(sh.tr(sh.cut(sh.printf("%s\n", "alpha:one", "beta:two"), "-d:", "-f1"), "[:lower:]", "[:upper:]"))
			== "ALPHA\nBETA",
		"nested pipelines"
	)
end)

define("command substitution", function()
	local expanded = sh.printf("<%s>\n", sh["$(*"].seq(1, 3) ")" )

	ok(tostring(expanded) == "<1>\n<2>\n<3>", "unquoted command substitution")

	local quoted = sh.printf("[%s]", sh["$("].seq(1, 3) ")" )

	ok(tostring(quoted) == "[1\n2\n3]", "quoted command substitution")

	ok(
		tostring(sh.wc(sh.printf("%s\n", sh["$("].printf("%s", "hi") ")"), sh.printf("%s\n", "there"), "-l")) == "2",
		"substitution works inside grouped pipeline inputs"
	)
end)

define("command concatenation", function()
	local result = sh.printf("%s", "Hello") .. " " .. sh.printf("%s", "Lua")

	ok(result == "Hello Lua", "concatenating command outputs")

	local chained = sh.printf("%s", "Hell") .. sh.printf("%s", "o W") .. sh.printf("%s", "orld")
	ok(chained == "Hello World", "multiple concatenations")
end)

define("command result access", function()
	local result = sh.seq(1, 3)

	ok(tostring(result) == "1\n2\n3", "result can be converted to a string")

	ok(result("exitcode") == 0, "successful command exit code")
	ok(result("signal") == 0, "successful command signal")

	local failed = sh.ls("/definitely-not-a-shelly-test-path")("2>/dev/null")

	ok(failed("exitcode") ~= 0, "failed command exit code")
end)

define("stderr redirection", function()
	local result = sh.ls("/definitely-not-a-shelly-test-path")("2>&1")
	ok(#tostring(result) > 0, "stderr is included in command output")
	ok(result("exitcode") ~= 0, "stderr redirection preserves exit code")

	result = sh.ls("/definitely-not-a-shelly-test-path")("2>&1")(">/dev/null")
	ok(#tostring(result) > 0, "stderr is included in command output")
	ok(result("exitcode") ~= 0, "stderr redirection preserves exit code")

	result = sh.ls("/definitely-not-a-shelly-test-path")(">/dev/null")("2>&1")
	ok(#tostring(result) == 0, "stderr is not included in command output")
	ok(result("exitcode") ~= 0, "stderr redirection preserves exit code")
end)

define("result clearing", function()
	local result = sh.seq(1, 3)

	ok(tostring(result) == "1\n2\n3", "initial resolution")

	result "clear"

	ok(getmetatable(result).result == nil, "clearing does clear the existing result")

	ok(tostring(result) == "1\n2\n3", "resolution after clearing")
end)

define("output access", function()
	local result = sh.printf("%s\n", "with newline")

	ok(result("output") == "with newline\n", "output accessor returns untrimmed output")
	ok(tostring(result) == "with newline", "string conversion trims surrounding whitespace")
end)

define("custom resolved field names", function()
	local custom = require("shelly").sh[nil]
	getmetatable(custom).run_cmd = function()
		return { output = "from output", exitcode = 0, signal = 0, stderr = "from stderr" }
	end
	getmetatable(custom).resolved_field_names = { "output", "exitcode", "stderr" }

	local cmd = custom.printf("%s", "x")

	ok(cmd("stderr") == "from stderr", "custom result fields can be read by name")
	ok(cmd("output") == "from output", "listed default names still read results")
	ok(not pcall(function() cmd("signal") end), "unlisted default names are rejected")

	local clone = custom[nil]
	ok(clone.printf("%s", "y")("stderr") == "from stderr", "clones inherit resolved field names")
end)

define("tricky redirect edgecase", function()
	local merged = sh.ls("/definitely-not-a-shelly-test-path")("2>&1")
	ok(#tostring(merged) ~= 0, "includes the error message")
	merged(function(opts) table.insert(opts.redirects, 1, ">/dev/null") end)
	merged "clear"
	ok(#tostring(merged) == 0, "0, but the exit code is unchanged")
end)

define("environment variables", function()
	ok(
		tostring(sh.printenv("SHELLY_TEST_VAR")({ SHELLY_TEST_VAR = "hello world" })) == "hello world",
		"table arguments set command environment variables"
	)

	ok(
		tostring(sh.printenv("SHELLY_TEST_VAR")(function(opts)
			opts.env = { SHELLY_TEST_VAR = "from callback" }
		end)) == "from callback",
		"option callbacks can set environment variables"
	)

	local assigned = sh.printenv("SHELLY_TEST_VAR")
	assigned.env = { SHELLY_TEST_VAR = "from assignment" }
	ok(tostring(assigned) == "from assignment", "environment variables can be assigned as options")

	local nested = sh.printenv("SHELLY_TEST_VAR")
	nested[{ "env", "SHELLY_TEST_VAR" }] = "nested assignment"
	ok(tostring(nested) == "nested assignment", "nested option keys set individual environment variables")

	local root = require("shelly").sh[nil]
	ok(
		tostring(root({ SHELLY_TEST_VAR = "parent scope" }).printenv("SHELLY_TEST_VAR")) == "parent scope",
		"parent commands pass environment variables to children"
	)

	ok(
		tostring(root(function(opts)
			opts.env = { SHELLY_TEST_VAR = "parent callback" }
		end).printenv("SHELLY_TEST_VAR")) == "parent callback",
		"parent option callbacks are inherited by children"
	)

	ok(
		tostring(root({ SHELLY_TEST_VAR = "parent" }).printenv("SHELLY_TEST_VAR")({ SHELLY_TEST_VAR = "child" }))
			== "child",
		"child environment variables override parent environment variables"
	)

	ok(
		tostring(sh.printenv("SHELLY_TEST_VAR")({ SHELLY_TEST_VAR = "first" }) "&&"
			.printenv("SHELLY_TEST_VAR")({ SHELLY_TEST_VAR = "second" })) == "first\nsecond",
		"environment variables apply to commands joined by operators"
	)
end)

define("escape option", function()
	ok(tostring(sh.printf("%s", "a b")) == "a b", "arguments are escaped by default")

	ok(
		tostring(sh.printf("%s", "a b")(function(opts)
			opts.escape = false
		end)) == "ab",
		"option callbacks can disable escaping"
	)

	local assigned = sh.printf("%s", "a b")
	assigned.escape = false
	ok(tostring(assigned) == "ab", "escaping can be disabled by option assignment")

	ok(
		tostring(sh.printenv("SHELLY_TEST_VAR")({ SHELLY_TEST_VAR = "$PATH" })(function(opts)
			opts.escape_env = false
		end)) == tostring(os.getenv("PATH")),
		"environment values are escaped unless escaping is disabled"
	)
end)

define("redirection options", function()
	local result = sh.ls("/definitely-not-a-shelly-test-path")(function(opts)
		opts.redirects = { "2>&1" }
	end)

	ok(#tostring(result) > 0, "option callbacks can redirect stderr to stdout")
	ok(result("exitcode") ~= 0, "callback redirections preserve exit codes")

	local assigned = sh.ls("/definitely-not-a-shelly-test-path")
	assigned.redirects = { "2>/dev/null" }

	ok(tostring(assigned) == "", "redirections can be assigned as options")
	ok(assigned("exitcode") ~= 0, "assigned redirections preserve exit codes")
end)

define("custom table argument rendering", function()
	ok(
		tostring(sh.printf("%s\n", { text = "custom" })(function(opts)
			opts.render_table_arg = function(_, value)
				return value
			end
		end)) == "custom",
		"option callbacks can replace table argument rendering"
	)

	local assigned = sh.printf("%s\n", { text = "assigned" })
	assigned.render_table_arg = function(_, value)
		return value
	end
	ok(tostring(assigned) == "assigned", "table argument rendering can be assigned as an option")
end)

define("operators and groups", function()
	ok(
		tostring(sh["true"]() "&&" .printf("%s", "second")) == "second",
		"AND runs the second command on success"
	)

	local skipped = sh["false"]() "&&" .printf("%s", "skipped")
	ok(tostring(skipped) == "", "AND short circuits when the first command fails")
	ok(skipped("exitcode") ~= 0, "AND preserves the failed exit code")

	ok(
		tostring(sh.printf("%s", "a") "&&" .printf("%s", "b") "&&" .printf("%s", "c")) == "abc",
		"AND accepts more than two commands"
	)

	ok(
		tostring(sh["false"]() "||" .printf("%s", "fallback")) == "fallback",
		"OR runs the fallback on failure"
	)

	local kept = sh["true"]() "||" .printf("%s", "skipped")
	ok(tostring(kept) == "", "OR skips the fallback on success")
	ok(kept("exitcode") == 0, "OR preserves the successful exit code")

	ok(
		tostring(sh.printf("%s", "a") ";" .printf("%s", "b")) == "ab",
		"semicolon runs commands in order"
	)

	local sequenced = sh.printf("%s", "one") ";" .printf("%s", "two")
	ok(tostring(sequenced) == "onetwo", "semicolon keeps output from earlier commands")
	ok(sequenced("exitcode") == 0, "semicolon reports the last command's exit code")

	ok(
		tostring(sh["{"].printf("%s", "one") ";" .printf("%s", "two") "}") == "onetwo",
		"brace groups run as a block"
	)

	ok(
		tostring(sh.wc(sh["{"].seq(1, 3) ";" .seq(4, 5) "}", "-l")) == "5",
		"brace groups can be used as pipeline inputs"
	)

	ok(
		tostring(sh["("].printf("%s", "a") ";" .printf("%s", "b") ")" "&&" .printf("%s", "c")) == "abc",
		"parenthesis groups compose with operators"
	)

	ok(
		tostring(sh["("]["("].printf("%s", "a")(")")(")")) == "a",
		"nested parentheses with the same closer run as a block"
	)

	ok(
		tostring(sh["("]["("].printf("%s", "a")(")")(";").printf("%s", "b")(")")) == "ab",
		"nested parentheses can be closed by different commands"
	)

	ok(
		tostring(sh.wc(sh["("]["("].seq(1, 2)(")")(")"), "-l")) == "2",
		"nested parentheses with the same closer work as pipeline inputs"
	)

	ok(
		tostring(sh["("].printf("%s", "a")[")"]) == "a",
		"indexed closers close groups"
	)

	ok(
		tostring(sh["{"].printf("%s", "a")["}"]) == "a",
		"indexed brace closers close groups"
	)

	ok(
		tostring(sh["("].printf("%s", "a")[";"].printf("%s", "b")[")"]) == "ab",
		"indexed separators work inside groups"
	)

	ok(
		tostring(sh["("].printf("%s", "a")["&&"].printf("%s", "b")[")"]) == "ab",
		"indexed operators run conditionally"
	)

	ok(
		tostring(sh["("]["("].printf("%s", "a")[")"][")"]) == "a",
		"nested indexed closers with the same character run as a block"
	)

	ok(
		tostring(sh["("].printf("%s", "a")(")")["&&"].printf("%s", "b")) == "ab",
		"called and indexed structural marks can be mixed"
	)

	ok(
		tostring(sh.wc(sh.seq(1, 3), "-l") "&&" .printf("%s", "done")) == "3\ndone",
		"operators support pipeline inputs"
	)

	ok(
		tostring(sh["{"].printf("%s", "a") ";" ["("].printf("%s", "b") ")" "}") == "ab",
		"a command can close several nested groups"
	)

	ok(
		tostring(sh["{"].printf("%s", "a") ";" ["("].printf("%s", "b") ")" "}" "&&" .printf("%s", "c")) == "abc",
		"separators apply after several closers"
	)
end)

define("operator validation", function()
	local function rejects(command)
		return not pcall(function()
			return command[nil]
		end)
	end

	ok(rejects(sh["("].printf("%s", "x")), "unclosed groups are rejected")
	ok(rejects(sh.printf("%s", "x") ")"), "unexpected closers are rejected")
	ok(rejects(sh["("].printf("%s", "x") "}"), "mismatched closers are rejected")
	ok(
		rejects(sh["{"].printf("%s", "a") ";" ["("].printf("%s", "b") "}" ")"),
		"mismatched multiple closers are rejected"
	)
	ok(not pcall(function() sh.printf("%s", "x") "bogus" end), "unknown call options are rejected")
	ok(rejects(sh["&&"].echo("x")), "separators are rejected before a command")
	ok(rejects(sh[")"].echo("x")), "closers are rejected before a command")
	ok(rejects(sh["2>/dev/null"].echo("x")), "redirects are rejected as index keys")
	ok(rejects(sh.echo("x")[")"]), "unexpected indexed closers are rejected")
	ok(rejects(sh["("].printf("%s", "x")["}"]), "mismatched indexed closers are rejected")
end)

define("parent command calls", function()
	ok(
		tostring(sh("printf")("%s", "from parent call")) == "from parent call",
		"commands can be called from the parent"
	)
	ok(tostring(sh("seq")(1, 3).wc("-l")) == "3", "parent commands can be chained into pipelines")
end)

define("lazy get_command and forwarded resolver arguments", function()
	local custom = require("shelly").sh[nil]
	local seen_self, seen_resolve
	local runs, generated = 0, 0
	getmetatable(custom).run_cmd = function(get_command, self, resolve)
		seen_self, seen_resolve = self, resolve
		runs = runs + 1
		local first = get_command()
		generated = generated + 1
		local second = get_command()
		generated = generated + 1
		return { output = first .. "|" .. second, exitcode = 0, signal = 0 }
	end

	local cmd = custom.printf("%s", "x")

	ok(runs == 0 and generated == 0, "nothing is generated before the runner asks for it")
	ok(tostring(cmd) == "printf %s x|printf %s x", "get_command() is lazy and can be called repeatedly")
	ok(runs == 1 and generated == 2, "the runner controls when generation happens")

	local multi_closer = require("shelly").sh[nil]
	local multi_runs = 0
	getmetatable(multi_closer).run_cmd = function(get_command)
		multi_runs = multi_runs + 1
		return { output = get_command(), exitcode = 0, signal = 0 }
	end
	local nested = multi_closer["{"].printf("%s", "a") ";" ["("].printf("%s", "b") ")" "}"
	local first_render = tostring(nested)
	local second_render = tostring(nested)
	ok(
		first_render == second_render and first_render == "{ printf %s a ; ( printf %s b ) ; }",
		"a multi-closer command renders consistently"
	)
	ok(multi_runs == 1, "a multi-closer command is only resolved once")

	ok(seen_self == cmd, "run_cmd receives the resolved command itself")
	ok(type(seen_resolve) == "function", "run_cmd receives the resolve checker")

	local ctx = seen_resolve(seen_self)
	ok(ctx and ctx.name == "printf", "the forwarded resolve returns the cleaned context")
	ok(ctx and ctx.args[1] == "%s", "that context contains the command arguments")

	local manual = require("shelly").sh[nil]
	getmetatable(manual).run_cmd = function(get_command, self, resolve)
		local context = resolve(self)
		return {
			output = context.name .. " " .. table.concat(context.args, " "),
			exitcode = 0,
			signal = 0,
		}
	end
	ok(tostring(manual.echo("a", "b")) == "echo a b", "runners can build from the forwarded arguments themselves")
end)

define("generated command options", function()
	local generator = require("shelly").sh[nil]
	getmetatable(generator).run_cmd = function(get_command, self, resolve)
		return { output = get_command(), exitcode = 0, signal = 0 }
	end

	ok(tostring(generator.printf("%s", "x", { l = true })) == "printf %s x -l", "boolean flags become switches")
	ok(
		tostring(generator.printf("%s", "x", { long = true })) == "printf %s x --long",
		"long keys use two dashes"
	)
	ok(tostring(generator.printf("%s", "x", { n = 3 })) == "printf %s x -n=3", "numeric flags include a value")
	ok(
		tostring(generator.printf("%s", "x", { s = "hello world" })) == "printf %s x -s='hello world'",
		"string flags are escaped"
	)
	ok(tostring(generator.printf("%s", "x", { l = false })) == "printf %s x", "false flags are omitted")

	ok(
		tostring(generator.printf("%s", "x")({ FOO = "bar" })) == "FOO=bar printf %s x",
		"environment variables are prefixed to commands"
	)

	ok(
		tostring(generator.printf("%s", "x")({ FOO = "$PATH" })(function(opts)
			opts.escape_env = false
		end)) == "FOO=$PATH printf %s x",
		"disabling escaping also works for environment values"
	)

	ok(
		tostring(generator.printf("%s", "x")(function(opts)
			opts.redirects = { "2>&1", ">/dev/null" }
		end)) == "printf %s x 2>&1 >/dev/null",
		"callbacks can append several redirections"
	)

	local redirected = generator.printf("%s", "x")
	redirected.redirects = { "2>&1" }
	ok(tostring(redirected) == "printf %s x 2>&1", "assigned redirections are appended to commands")

	ok(
		tostring(generator.printf("[%s]", generator["$(*"].seq(1, 2) ")")) == "printf '[%s]' $( seq 1 2 )",
		"unquoted command substitution is generated correctly"
	)

	ok(
		tostring(generator.printf("<%s>", generator["$("].seq(1, 2) ")")) == 'printf \'<%s>\' "$( seq 1 2 )"',
		"quoted command substitution is generated correctly"
	)

	ok(
		tostring(
			generator.wc(
				generator.printf("%s\\n", generator["$("].printf("%s", "hi") ")"),
				generator.printf("%s\\n", "there"),
				"-l"
			)
		) == "{ printf '%s\\n' \"$( printf %s hi )\" ; printf '%s\\n' there ; } | wc -l",
		"substitution inside grouped inputs is generated correctly"
	)

	ok(
		tostring(generator.seq(1, 10):wc("-l")) == "{ seq 1 10 ; seq 1 10 ; } | wc -l",
		"the colon receiver is grouped as a pipeline input"
	)

	ok(
		tostring(generator.seq(1, 10):wc(generator.seq(20, 25), "-l"))
			== "{ seq 1 10 ; seq 1 10 ; seq 20 25 ; } | wc -l",
		"a colon chained parent is grouped with other pipeline inputs"
	)

	ok(
		tostring(generator.seq(1, 3):wc(generator.seq(4, 5), "-l") "&&" .printf("%s", "done"))
			== "{ seq 1 3 ; seq 1 3 ; seq 4 5 ; } | wc -l && printf %s done",
		"colon receivers and explicit separators compose with grouped inputs"
	)

	ok(
		tostring(generator.seq(1, 10).wc(generator.seq(20, 25), "-l"))
			== "{ seq 1 10 ; seq 20 25 ; } | wc -l",
		"a dot chained parent is grouped with other pipeline inputs"
	)

	ok(
		tostring(generator.seq(1, 3).wc("-l").tr("-d", " ")) == "seq 1 3 | wc -l | tr -d ' '",
		"dot chained commands without extra inputs keep using simple pipelines"
	)

	ok(
		tostring(generator.printf("%s", "a") "&&" .printf("%s", "b")) == "printf %s a && printf %s b",
		"operators generate short circuit chains"
	)

	ok(
		tostring(generator.a() "&&" .b(generator.c())) == "{ a ; c ; } && b",
		"an operator connects grouped inputs to the command"
	)

	ok(
		tostring(generator.a() "|" .b(generator.c())) == "{ a ; c ; } | b",
		"an explicit pipe matches the default pipe with grouped inputs"
	)

	ok(
		tostring(generator.printf("%s", "a") "||" .printf("%s", "b") "||" .printf("%s", "c"))
			== "printf %s a || printf %s b || printf %s c",
		"operators chain without extra blocks"
	)

	ok(
		tostring(generator.printf("%s", "a") ";" .printf("%s", "b")) == "printf %s a ; printf %s b",
		"semicolon generates a sequence"
	)

	ok(
		tostring(generator.printf("%s", "a") ";" .middle.printf("%s", "b"))
			== "printf %s a ; middle | printf %s b",
		"explicit separators apply to pending commands in a chain"
	)

	ok(
		tostring(generator.printf("%s", "a") ";" .ignored) == "printf %s a ; ignored",
		"terminal pending commands keep pending separators"
	)

	ok(
		tostring(generator.ls.wc("-l")) == "ls | wc -l",
		"bare indexing chains commands with pipes"
	)

	ok(
		tostring(generator.git.config.user("x")) == "git | config | user x",
		"multiple pending keys become piped commands"
	)

	ok(
		tostring(generator["{"].printf("%s", "a") ";" .printf("%s", "b") "}")
			== "{ printf %s a ; printf %s b ; }",
		"brace groups generate a grouped sequence"
	)

	ok(
		tostring(generator["{"].printf("%s", "a") ";" ["("].printf("%s", "b") ")" "}")
			== "{ printf %s a ; ( printf %s b ) ; }",
		"a command can close several nested groups"
	)

	ok(
		tostring(generator["{"].printf("%s", "a") ";" ["("].printf("%s", "b") ")" "}" "&&" .printf("%s", "c"))
			== "{ printf %s a ; ( printf %s b ) ; } && printf %s c",
		"separators apply after all closers are consumed"
	)

	ok(
		tostring(generator["("]["("].printf("%s", "a")(")")(")")) == "( ( printf %s a ) )",
		"nested parentheses share a closer character"
	)

	ok(
		tostring(generator["("]["("].printf("%s", "a")(")")(";").printf("%s", "b")(")"))
			== "( ( printf %s a ) ; printf %s b )",
		"nested parentheses can be closed by different commands"
	)

	ok(
		tostring(generator["$("]["$("].echo("a")(")")(")")) == "\"$( \"$( echo a )\" )\"",
		"nested substitutions share a closer character"
	)

	ok(
		tostring(generator["$("]["("].echo("a")(")")(")")) == "\"$( ( echo a ) )\"",
		"a substitution can contain a group closed by the same character"
	)

	ok(
		tostring(generator["("]["$("].echo("a")(")")(")")) == "( \"$( echo a )\" )",
		"a group can contain a substitution closed by the same character"
	)

	ok(
		tostring(generator[">("]["<("].echo("a")(")")(")")) == ">(<(echo a))",
		"nested process substitutions share a closer character"
	)

	ok(
		tostring(generator.printf("%s", "a")["&&"].printf("%s", "b")) == "printf %s a && printf %s b",
		"indexed separators generate operators"
	)

	ok(
		tostring(generator.printf("%s", "a")[";"].middle.printf("%s", "b"))
			== "printf %s a ; middle | printf %s b",
		"indexed separators attach to the preceding command"
	)

	ok(
		tostring(generator["("].printf("%s", "a")[")"]) == "( printf %s a )",
		"indexed closers generate groups"
	)

	ok(
		tostring(generator["{"].printf("%s", "a")["}"]) == "{ printf %s a ; }",
		"indexed brace closers generate groups"
	)

	ok(
		tostring(generator["("].printf("%s", "a")[")"]["&&"].printf("%s", "b"))
			== "( printf %s a ) && printf %s b",
		"indexed closers and separators compose"
	)

	ok(
		tostring(generator["("]["("].printf("%s", "a")[")"][")"]) == "( ( printf %s a ) )",
		"nested indexed closers share a closer character"
	)

	ok(
		tostring(generator["$("]["$("].echo("a")[")"][")"]) == "\"$( \"$( echo a )\" )\"",
		"nested indexed substitutions share a closer character"
	)

	ok(
		tostring(generator["("].printf("%s", "a")(")")["&&"].printf("%s", "b"))
			== "( printf %s a ) && printf %s b",
		"called closers mix with indexed separators"
	)

	ok(
		tostring(generator["("].printf("%s", "a")[")"]()("&&").printf("%s", "b"))
			== "( printf %s a ) && printf %s b",
		"second calls on indexed closers are applied to the preceding command"
	)

	ok(
		tostring(generator.printf("%s", "x", { l = true })(function(opts)
			opts.render_table_arg = function(k, value)
				return "--" .. k .. "=" .. tostring(value)
			end
		end)) == "printf %s x --l=true",
		"callbacks can replace table argument rendering"
	)

	local custom = generator.printf("%s", "x", { l = true })
	custom.render_table_arg = function(k, value)
		return "--" .. k .. "=" .. tostring(value)
	end
	ok(tostring(custom) == "printf %s x --l=true", "table argument rendering can be assigned as an option")

	local no_escape = require("shelly").sh[nil]
	getmetatable(no_escape).run_cmd = function(get_command, self, resolve)
		return { output = get_command(), exitcode = 0, signal = 0 }
	end
	no_escape.escape = false
	ok(tostring(no_escape.printf("%s", "a b")) == "printf %s a b", "root escape options are inherited")
end)

define("example expression", function()
	local generator = require("shelly").sh[nil]
	getmetatable(generator).run_cmd = function(get_command, self, resolve)
		return { output = get_command(), exitcode = 0, signal = 0 }
	end

	local command = generator["{"].echo "start" ";" ["("].echo "a" .tr("a-z", "A-Z") ")" "&&" .echo "ok" "||"
		.echo "fail" "}" "&&" .echo("finished", generator["$("].echo "nested" ")") ";" .echo "last"

	ok(
		tostring(command)
			== "{ echo start ; ( echo a | tr 'a-z' 'A-Z' ) && echo ok || echo fail ; } && echo finished \"$( echo nested )\" ; echo last",
		"the example expression generates the documented shell command"
	)
end)
