local sh = -require('shelly').sh0

-- any shell command can be called as a function
print('User:', sh.whoami())
print('Current directory:', sh.pwd())

-- commands can be grouped into the pipeline as nested functions
print('Files in /bin:', sh.wc(sh.ls('/bin'), '-l'))

-- commands can be chained as in unix shell pipeline
print(sh.echo('Hello World'):sed("s/Hello/Goodbye/g"))
-- Lua allows to omit parens
print(sh.echo 'Hello World' :sed "s/Hello/Goodbye/g")

-- shelly allows you to concatenate command outputs with ..
print((sh.echo 'Hello World' :sed "s/Hello/Goodbye/g") .. " " .. sh.echo 'Hello Lua' :sed "s/Hello/Goodbye/g")

-- intermediate output in the pipeline can be stored into variables
local sedecho = sh.sed(sh.echo('hello', 'world'), 's/world/Lua/g')
print('output:', sedecho)
print('exit code:', sedecho "exitcode")
local res = sh.tr(sedecho, '[[:lower:]]', '[[:upper:]]')
print('output+tr:', res)

print(sh.echo 'Hello world' :sed "s/Hello/Goodbye/g")
print(sh.sed(sh.echo 'Hello world', sh.echo 'Hello world', "s/Hello/Goodbye/g"))
print(sh.echo 'Hello World' :sed(sh.echo 'Hello World', sh.echo 'Hello World' :sed(sh.echo 'Hello World', "s/Hello/Goodbye/g"), "s/World/Universe/g"))
