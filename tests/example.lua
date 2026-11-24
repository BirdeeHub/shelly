---@type Shelly.Sh.Root
local shelly = require('shelly')

do
    local sh = shelly.sh()
    local sh_mt = getmetatable(sh)
    sh_mt.run_cmd = function (get_cmd)
	    return { output = get_cmd() }
    end
    sh_mt.resolved_field_names = { "output" }

    -- ( echo a ) && echo b
    print(sh["("].echo("a")[")"]()("&&").echo("b"))

    -- export 'MY_VAR=hello' ; MY_VAR="$PATH" echo "$MY_VAR"
    print(sh.export "MY_VAR=hello" ";" .echo '"$MY_VAR"' { MY_VAR = '"$PATH"' } (function(opts)
	opts.escape_env = false
	opts.escape = false
    end))

    -- { echo start ; ( echo a | tr 'a-z' 'A-Z' ) && echo ok || echo fail ; } && echo finished "$( echo nested )" ; echo last
    print(
	sh["{"]
	    .echo "start" ";"
	    ["("].echo "a" .tr("a-z", "A-Z") ")" "&&" .echo "ok" "||" .echo "fail"
	"}" "&&" .echo("finished", sh["$("].echo "nested" ")") ";"
	.echo "last"
    )

    -- { seq 1 10 ; seq 1 10 ; } | wc -l
    print(sh.seq(1, 10).wc(sh.seq(1, 10), "-l"))

    -- { printf %s a ; ( printf %s b ) ; }
    print(sh["{"].printf("%s", "a") ";" ["("].printf("%s", "b") ")" "}")

    -- journalctl --header 2>/dev/null | grep 'File path: ' | awk '{print $3}' | xargs du -sb | awk '{sum += $1} END {print sum}'
    print(
	sh.journalctl "--header" "2>/dev/null"
	. grep "File path: "
	. awk "{print $3}"
	. xargs("du", "-sb")
	. awk "{sum += $1} END {print sum}"
    )
end

do
    local sh = shelly.sh()
    print(sh["true"]["&&"].printf("%s", "first"))
    print(sh["true"]() "&&" .printf("%s", "second"))

    print(sh.printenv('MY_VAR') { MY_VAR = "$PATH" } (function(opts)
	opts.escape_env = false
    end)) -- expanded PATH

    print(sh.export "MY_VAR=hello" ";" .echo '"$MY_VAR"' { MY_VAR = '"$PATH"' } (function(opts)
	opts.escape_env = false
	opts.escape = false
    end)) -- hello
end
