local define, test_dir = ...
local sh = -require("shelly").sh0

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

define("command pipelines", function()
	ok(tostring(sh.wc(sh.seq(1, 10), "-l")) == "10", "nested pipeline")

	ok(tostring(sh.seq(1, 10):wc("-l")) == "10", "chained pipeline")

	ok(tostring(sh.wc(sh.seq(1, 10), sh.seq(20, 25), "-l")) == "16", "multiple pipeline inputs")

	ok(
		tostring(sh.tr(sh.cut(sh.printf("%s\n", "alpha:one", "beta:two"), "-d:", "-f1"), "[:lower:]", "[:upper:]"))
			== "ALPHA\nBETA",
		"nested pipelines"
	)
end)

define("command substitution", function()
	local quoted = sh.printf("[%s]", sh.seq(1, 3)("$()"))

	ok(tostring(quoted) == "[1\n2\n3]", "quoted command substitution")

	local expanded = sh.printf("<%s>\n", sh.seq(1, 3)("$()*"))

	ok(tostring(expanded) == "<1>\n<2>\n<3>", "unquoted command substitution")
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

	result("clear")

	ok(getmetatable(result).result == nil, "clearing does clear the existing result")

	ok(tostring(result) == "1\n2\n3", "resolution after clearing")
end)
