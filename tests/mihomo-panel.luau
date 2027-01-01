-- From noctalia-v5/: luau tests/mihomo-panel.luau -a "$(<noctalia-v5-plugins/mihomo-v5/panel.luau)"
-- No subprocesses: queue commands until the test supplies their results.
local source = ...
local tree, requests = nil, {}
panel = { render = function(value) tree = value end }
ui = setmetatable({}, { __index = function()
    return function(props, children) props.children = children or {}; return props end
end })
noctalia = {
    pluginDir = function() return "test" end,
    setUpdateInterval = function() end,
    string = { trim = function(s) return s end },
    json = { decode = function(value) return type(value) == "table" and value or nil end },
    runAsync = function(argv, callback, timeout)
        table.insert(requests, { op = argv[2], callback = callback, timeout = timeout or 5000 })
        return true
    end,
}
assert(loadstring(source))()

local function find(text, item)
    item = item or tree
    if item.text == text then return item end
    for _, child in ipairs(item.children) do
        local found = find(text, child)
        if found then return found end
    end
end
local function reply(op, output, elapsed)
    local req = assert(table.remove(requests, 1), `missing {op}`)
    assert(req.op == op, `unexpected {req.op} instead of {op}`)
    local timeout = elapsed and elapsed >= req.timeout
    req.callback({ stdout = timeout and "" or output, timedOut = timeout, exitCode = timeout and -1 or 0 })
    return req.timeout
end
local active = {
    service = "active", mode = "global", tun = true, count = 0, status = { state = "active", node = "A" },
    group = "GLOBAL", selected = "A", manual = true, groups = { "GLOBAL" },
    nodes = { { name = "A", type = "VMess", delay = 42 } },
}
local function ready()
    assert(find("停止代理") and find("本组测速") and not find("重试读取"))
    assert(#requests == 0, "no repeated writes or probes")
end

onOpen()
reply("view", { service = "inactive" })
find("启动代理").onClick()
assert(reply("start", { ok = true }, 6300) > 20000)
reply("view", { service = "activating" })
update()
reply("view", active)
ready()

for _, elapsed in ipairs({ 5140, 65000 }) do
    find("本组测速").onClick()
    update()
    assert(#requests == 1, "poll should wait for the action")
    assert(reply("delay", { ok = true }, elapsed) > 8000)
    reply("view", active)
    ready()
end

-- The service started even though the acknowledgement went missing.
onClose()
onOpen()
reply("view", { service = "inactive" })
find("启动代理").onClick()
reply("start", "")
reply("view", { service = "activating" })
update()
reply("view", active)
ready()

-- A genuine read error is visible, but a successful automatic poll clears it.
update()
reply("view", { service = "active", error = "unavailable" })
assert(find("重试读取"))
update()
reply("view", active)
ready()
print("Mihomo panel: startup, slow/expired probe, lost acknowledgement and read recovery passed")
