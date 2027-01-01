--!nonstrict
-- Only poll the full controller snapshot while this panel is open. The small
-- status stream used by the bar is independent of the panel's lifetime.
local opened, loading = false, false
local revision, frame, rendering = 0, 0, false
local service, readError, prompt = nil, nil, nil
local serviceNames = {
    active = "服务运行中", inactive = "服务已停止", failed = "服务失败",
    activating = "服务启动中…", deactivating = "服务停止中…",
    external = "外部控制器", unknown = "服务状态未知",
}
local data, busy, problem = nil, nil, nil
local pendingPower = nil
local tab, group, page = "nodes", "", 1
local search, sorted, confirming = "", false, false
local preview, removing, notice = nil, nil, nil
local downRate, upRate = "—", "—"
local modes = { { "rule", "规则" }, { "global", "全局" }, { "direct", "直连" } }

noctalia.setUpdateInterval(2000)

local function bytes(value)
    for _, unit in ipairs({ "B", "KB", "MB", "GB", "TB" }) do
        if value < 1024 or unit == "TB" then
            return string.format(value < 10 and unit ~= "B" and "%.1f %s" or "%.0f %s", value, unit)
        end
        value /= 1024
    end
end

-- runAsync defaults to 5 s, the probe deadline alone. Allow for systemctl,
-- controller requests and Python startup. Noctalia caps this argument at 60 s.
local timeoutMs = {
    start = 30000, stop = 30000, delay = 22000,
    import = 60000, update = 60000, activate = 60000, rollback = 60000,
}

local function run(args, done)
    -- Pass the original Unicode names as argv, never interpolate them into shell code.
    local command = { "mihomoctl" }
    for _, arg in ipairs(args) do table.insert(command, arg) end
    local started = noctalia.runAsync(command, function(result)
        if result.timedOut then
            done({ error = "Mihomo 助手响应超时" })
            return
        end
        if result.stdoutTruncated then
            done({ error = "Mihomo 助手输出被截断" })
            return
        end
        local valid, decoded = pcall(noctalia.json.decode, result.stdout or "")
        if valid and type(decoded) == "table" and (result.exitCode == 0 or decoded.error or decoded.service) then
            done(decoded)
        else
            -- Never include stdout/stderr: these may contain private proxy data.
            local reason = (result.stdout or "") == "" and "没有返回数据" or "返回格式错误"
            done({ error = `Mihomo 助手{reason}（退出码 {result.exitCode or -1}）` })
        end
    end, timeoutMs[args[1]] or 12000)
    if not started then done({ error = "无法启动 Mihomo 助手" }) end
end

local function refresh(force)
    if not opened or busy or (loading and not force) then return end
    loading = true
    revision += 1
    local request = revision
    local profiles = tab == "subscription"
    local args = profiles and { "profiles" } or { "view", tab, tab == "nodes" and group or tostring(page) }
    if force then
        service, readError, prompt = nil, nil, nil
        render()
    end
    run(args, function(nextData)
        if request ~= revision then return end
        loading = false
        local previous = service
        service = nextData.service
        if previous ~= service then prompt = nil end
        -- A late/empty action reply does not mean the unit failed. Reconcile
        -- against the actual state, without ever repeating a write or probe.
        if pendingPower and service == pendingPower then
            pendingPower, problem = nil, nil
        end
        if not force and not profiles and not nextData.error then notice = nil end
        readError = nextData.error
        if profiles then
            data = not readError and type(nextData.profiles) == "table" and nextData or nil
            if not data then readError = readError or "无法读取本地订阅" end
        elseif readError or type(nextData.status) ~= "table" or type(nextData[tab]) ~= "table" then
            data, downRate, upRate = nil, "—", "—"
            if service == "active" or service == "external" then
                readError = readError or "控制器尚未就绪"
            elseif not serviceNames[service] or service == "unknown" then
                readError = readError or "无法确认服务状态，请检查 Mihomo 助手"
            end
        else
            if data and data.stamp and nextData.stamp then
                local elapsed = nextData.stamp - data.stamp
                if elapsed >= 0.5 then
                    downRate = bytes(math.max(0, nextData.down - data.down) / elapsed) .. "/s"
                    upRate = bytes(math.max(0, nextData.up - data.up) / elapsed) .. "/s"
                end
            end
            data = nextData
            page = data.page or 1
        end
        render()
    end)
end

local function act(message, args)
    if not opened or busy then return end
    -- A poll started before this action must not overwrite the new selection.
    revision += 1
    local request = revision
    busy, loading, confirming, problem = message, false, false, nil
    preview, removing, notice, prompt, readError = nil, nil, nil, nil, nil
    local action = args[1]
    pendingPower = nil
    render()
    run(args, function(result)
        busy = nil
        if request ~= revision then
            -- A closed/reopened panel waits for the outstanding command, not its old UI result.
            refresh(true)
            return
        end
        problem = result.error
        if action == "copy-secret" or action == "webui" then
            -- Never echo clipboard contents, URLs or diagnostics from these commands.
            local copy = action == "copy-secret"
            if problem or result.ok ~= true then
                problem = copy and "复制失败，请检查服务和剪贴板" or "无法打开本地 WebUI，请检查服务和浏览器"
            else
                notice = copy and "API 密钥已复制，仅供粘贴一次。请勿分享并清除剪贴板记录。" or "已请求打开本地 WebUI"
            end
        elseif not problem then
            notice = result.message
        end
        if not problem and (action == "mode" or action == "activate" or action == "rollback") then group, search = "", "" end
        if tab == "subscription" then
            if action == "preview" or (problem and action ~= "start" and action ~= "stop") then
                if not problem then preview = result end
                render()
                return
            end
        end
        if action == "start" or action == "stop" then
            if problem then pendingPower = action == "start" and "active" or "inactive" end
            data, downRate, upRate = nil, "—", "—"
        elseif action == "delay" and problem then
            -- A failed probe is not a failed panel read. Keep the node list
            -- usable and show the outcome until the next successful poll.
            notice, problem = `测速未确认：{problem}`, nil
        end
        refresh(true)
    end)
end

local function showTab(nextTab)
    if busy or tab == nextTab then return end
    tab, confirming, problem, data, pendingPower = nextTab, false, nil, nil, nil
    preview, removing, notice = nil, nil, nil
    downRate, upRate = "—", "—"
    refresh(true)
end

local function showGroup(name)
    if not data or not name or busy or name == data.group then return end
    group, search, problem = name, "", nil
    refresh(true)
end

-- Bind explicit commands to the visible frame, never to a toggle's onChange.
local function click(callback)
    local current = frame
    return function(...)
        if opened and not busy and not rendering and current == frame then callback(...) end
    end
end

local function serviceRow()
    local label = serviceNames[service] or (loading and "读取服务中…" or (data and "助手未报告服务状态" or "服务状态未知"))
    local items = { ui.label({ text = label, flexGrow = 1,
        color = service == "failed" and "error" or "on_surface_variant" }) }
    if service == "inactive" or service == "failed" then
        table.insert(items, ui.button({ key = "service-start", text = "启动代理", enabled = not busy,
            onClick = click(function() act("正在启动代理…", { "start" }) end) }))
    elseif service == "active" then
        table.insert(items, ui.button({ key = "webui", text = "本地 WebUI", controlSize = "sm", variant = "outline",
            enabled = not busy, onClick = click(function() act("正在打开本地 WebUI…", { "webui" }) end) }))
        table.insert(items, ui.button({ key = "secret", text = "API 密钥", controlSize = "sm", variant = "outline",
            tooltip = "复制 API 密钥（敏感，仅供粘贴一次）", enabled = not busy, onClick = click(function()
                prompt, preview, removing = "secret", nil, nil
                render()
            end) }))
        table.insert(items, ui.button({ key = "service-stop", text = "停止代理", controlSize = "sm",
            variant = "destructive", enabled = not busy,
            onClick = click(function() act("正在停止代理…", { "stop" }) end) }))
    end
    return ui.row({ gap = 6, align = "center" }, items)
end

local function controls(snapshot)
    local buttons = {}
    for _, mode in ipairs(modes) do
        local id = mode[1]
        table.insert(buttons, ui.button({
            key = id, text = mode[2], flexGrow = 1, controlSize = "sm", enabled = not busy,
            variant = snapshot.mode == id and "primary" or "outline",
            onClick = function()
                if snapshot.mode ~= id then act("正在切换模式…", { "mode", id }) end
            end,
        }))
    end
    table.insert(buttons, ui.label({ text = "TUN", color = "on_surface_variant" }))
    table.insert(buttons, ui.toggle({
        key = `tun-{tostring(snapshot.tun)}-{tostring(busy ~= nil)}`, checked = snapshot.tun,
        enabled = not busy, onChange = click(function(value)
            local enabled = tostring(value)
            if (enabled == "true" or enabled == "false") and enabled ~= tostring(snapshot.tun) then
                act("正在切换 TUN…", { "tun", enabled })
            end
        end),
    }))
    return ui.row({ gap = 8, align = "center" }, buttons)
end

local function nodeRow(snapshot, node)
    local selected = node.name == snapshot.selected
    local isGroup = table.find(snapshot.groups, node.name) ~= nil
    local delay = tonumber(node.delay)
    local latency = not delay and "测速" or (delay == 0 and "超时" or `{delay}ms`)
    local detail = isGroup and node.target or node.type
    local children = {
        ui.button({
            text = node.name, glyph = selected and "check" or (isGroup and "route" or "world"),
            tooltip = node.name, contentAlign = "start", controlSize = "sm", flexGrow = 1,
            variant = selected and "primary" or "ghost", enabled = not busy and (snapshot.manual or selected),
            onClick = function()
                if snapshot.manual and not selected then
                    act("正在切换节点…", { "select", snapshot.group, node.name })
                end
            end,
        }),
        ui.label({ text = detail, maxLines = 1, maxWidth = 84, fontSize = 12, color = "on_surface_variant" }),
    }
    if isGroup then
        table.insert(children, ui.button({
            glyph = "chevron-right", tooltip = "打开策略组", variant = "ghost", width = 80,
            controlSize = "sm", enabled = not busy, onClick = function() showGroup(node.name) end,
        }))
    else
        table.insert(children, ui.button({
            text = latency, width = 80, tooltip = "测试此节点的延迟", controlSize = "sm",
            variant = "outline", enabled = not busy and node.type ~= "Reject" and node.type ~= "RejectDrop",
            onClick = function() act("正在测试节点延迟…", { "delay", "proxies", node.name }) end,
        }))
    end
    return ui.row({ key = node.name, gap = 8, align = "center", padding = 3, radius = 9,
        fill = selected and "primary/0.12" or "surface_variant/0.18" }, children)
end

local function sortDelay(node)
    return node.delay and node.delay > 0 and node.delay or math.huge
end

local function nodeList(body, snapshot)
    local nodes, query = {}, string.lower(noctalia.string.trim(search))
    for _, node in ipairs(snapshot.nodes) do
        if string.find(string.lower(node.name .. " " .. node.type), query, 1, true) then
            table.insert(nodes, node)
        end
    end
    if sorted then
        table.sort(nodes, function(a, b)
            local first, second = sortDelay(a), sortDelay(b)
            if first == second then return a.name < b.name end
            return first < second
        end)
    end
    table.insert(body, ui.row({ gap = 8, align = "center" }, {
        ui.select({
            key = `group-{snapshot.group}`, options = snapshot.groups, flexGrow = 1,
            selectedIndex = table.find(snapshot.groups, snapshot.group) - 1, enabled = not busy,
            onChange = click(function(index)
                if tonumber(index) then showGroup(snapshot.groups[tonumber(index) + 1]) end
            end),
        }),
        ui.button({
            glyph = "gauge", text = snapshot.manual and "本组测速" or "自动策略", enabled = not busy and snapshot.manual,
            variant = "secondary", onClick = function() act("正在测试本组延迟…", { "delay", "group", snapshot.group }) end,
        }),
    }))
    table.insert(body, ui.row({ gap = 8, align = "center" }, {
        ui.input({ key = `search-{snapshot.group}`, value = search, flexGrow = 1,
            placeholder = `搜索节点或协议 · {#snapshot.nodes} 项`,
            onChange = function(value) search = value or ""; render() end }),
        ui.button({ glyph = "arrows-sort", tooltip = sorted and "恢复订阅顺序" or "按延迟排序",
            variant = sorted and "primary" or "outline", onClick = function() sorted = not sorted; render() end }),
    }))
    local rows = {}
    for _, node in ipairs(nodes) do table.insert(rows, nodeRow(snapshot, node)) end
    if #rows == 0 then table.insert(rows, ui.label({ text = "没有匹配的节点", textAlign = "center" })) end
    table.insert(body, ui.scroll({ key = `nodes-{snapshot.group}-{search}-{tostring(sorted)}`,
        flexGrow = 1, gap = 4, align = "stretch" }, rows))
end

local function connectionList(body, snapshot)
    local actions = {
        ui.label({ text = `↓ {bytes(snapshot.down)}   ↑ {bytes(snapshot.up)}`, flexGrow = 1, color = "on_surface_variant" }),
    }
    if confirming then
        table.insert(actions, ui.button({ text = "取消", variant = "ghost", controlSize = "sm",
            onClick = function() confirming = false; render() end }))
    end
    table.insert(actions, ui.button({
        glyph = "link-off", text = confirming and "确认全部断开" or "断开全部", controlSize = "sm",
        variant = confirming and "destructive" or "outline", enabled = not busy and snapshot.count > 0,
        onClick = function()
            if confirming then act("正在断开连接…", { "close-all", "confirm" })
            else confirming = true; render() end
        end,
    }))
    table.insert(body, ui.row({ gap = 6, align = "center" }, actions))
    local rows = {}
    for _, conn in ipairs(snapshot.connections) do
        table.insert(rows, ui.row({ key = conn.id, gap = 8, padding = 8, align = "center", radius = 9,
            fill = "surface_variant/0.22" }, {
            ui.column({ gap = 3, flexGrow = 1, align = "stretch" }, {
                ui.label({ text = conn.host, maxLines = 1, maxWidth = 345 }),
                ui.label({ text = `{conn.app} · {conn.via}   ↓ {bytes(conn.down)}   ↑ {bytes(conn.up)}`,
                    maxLines = 1, maxWidth = 345, fontSize = 12, color = "on_surface_variant" }),
            }),
            ui.button({ glyph = "x", tooltip = "断开此连接", variant = "ghost", enabled = not busy,
                onClick = function() act("正在断开连接…", { "close", conn.id }) end }),
        }))
    end
    if #rows == 0 then table.insert(rows, ui.label({ text = "暂无活动连接", textAlign = "center" })) end
    table.insert(body, ui.scroll({ key = `connections-{page}`, flexGrow = 1, gap = 5, align = "stretch" }, rows))
    if snapshot.pages > 1 then
        table.insert(body, ui.row({ gap = 8, align = "center", justify = "center" }, {
            ui.button({ glyph = "chevron-left", enabled = not busy and page > 1,
                onClick = function() page -= 1; refresh(true) end }),
            ui.label({ text = `{page} / {snapshot.pages}` }),
            ui.button({ glyph = "chevron-right", enabled = not busy and page < snapshot.pages,
                onClick = function() page += 1; refresh(true) end }),
        }))
    end
end

local function profileCard(profile, external)
    local id, active = profile.id, profile.active
    local enabled = not busy and not loading
    local traffic = "流量未知"
    if profile.total > 0 then traffic = `已用 {bytes(profile.used)} / {bytes(profile.total)}`
    elseif profile.used > 0 then traffic = `已用 {bytes(profile.used)}` end
    local expiry = profile.expire ~= "" and `{profile.expire} 到期` or "到期时间未知"
    local actions = {}
    if removing == id and not active then
        table.insert(actions, ui.label({ text = "删除此本地订阅？", flexGrow = 1, color = "error" }))
        table.insert(actions, ui.button({ text = "取消", variant = "ghost", controlSize = "sm",
            onClick = function() removing = nil; render() end }))
        table.insert(actions, ui.button({ text = "确认删除", variant = "destructive", controlSize = "sm", enabled = enabled,
            onClick = function() act("正在删除订阅…", { "remove", id, "confirm" }) end }))
    else
        table.insert(actions, ui.label({ text = `更新于 {profile.updated}`, flexGrow = 1, maxLines = 1,
            fontSize = 12, color = "on_surface_variant" }))
        table.insert(actions, ui.button({ text = "更新", controlSize = "sm", variant = "outline", enabled = enabled,
            onClick = function() act("正在更新订阅…", { "update", id }) end }))
        if not active or external then
            table.insert(actions, ui.button({ text = active and "应用配置" or "选用配置", controlSize = "sm", enabled = enabled,
                onClick = function() act("正在选用配置…", { "activate", id }) end }))
        end
        if not active then
            table.insert(actions, ui.button({ text = "删除", controlSize = "sm", variant = "ghost", enabled = enabled,
                onClick = function() removing, preview, notice, problem, prompt = id, nil, nil, nil, nil; render() end }))
        end
    end
    return ui.column({ key = id, gap = 6, padding = 12, radius = 12, align = "stretch",
        fill = active and "primary/0.12" or "surface_variant/0.22" }, {
        ui.row({ gap = 6, align = "center" }, {
            ui.label({ text = `{profile.origin} · {id:sub(1, 5)}`, fontWeight = "bold", flexGrow = 1, maxWidth = 315, maxLines = 1 }),
            ui.label({ text = active and "当前选用" or "", color = "primary", fontSize = 12 }),
        }),
        ui.label({ text = `{profile.nodes} 节点   ·   {profile.groups} 策略组   ·   {profile.rules} 规则`, fontSize = 13 }),
        ui.label({ text = `{traffic}   ·   {expiry}`, fontSize = 12, color = "on_surface_variant" }),
        ui.row({ gap = 5, align = "center" }, actions),
    })
end

local function subscriptionView(body)
    local draft = preview
    local enabled = not busy and not loading
    if prompt == "rollback" and data and data.canRollback then
        table.insert(body, ui.row({ gap = 6, align = "center" }, {
            ui.label({ text = "回退至上一份配置？", flexGrow = 1, color = "warning" }),
            ui.button({ key = "rollback-cancel", text = "取消", variant = "ghost",
                onClick = click(function() prompt = nil; render() end) }),
            ui.button({ key = "rollback-confirm", text = "确认回退", variant = "destructive", enabled = enabled,
                onClick = click(function() act("正在回退配置…", { "rollback", "confirm" }) end) }),
        }))
    elseif draft then
        table.insert(body, ui.label({ text = `订阅来源 · {draft.origin}`, maxLines = 2, color = "primary" }))
        if draft.origin:sub(1, 5) == "http:" then
            table.insert(body, ui.label({ text = "未使用 HTTPS，订阅内容可能被窃听或篡改。", color = "warning" }))
        end
        table.insert(body, ui.row({ gap = 8 }, {
            ui.button({ text = "取消", variant = "outline", flexGrow = 1,
                onClick = function() preview = nil; render() end }),
            ui.button({ text = "确认导入", glyph = "file-import", flexGrow = 1, enabled = enabled,
                onClick = function() act("正在下载并导入订阅…", { "import", draft.fingerprint }) end }),
        }))
    else
        local actions = { ui.button({ text = "从剪贴板预览订阅", glyph = "clipboard", enabled = enabled, flexGrow = 1,
            onClick = function() act("正在读取订阅来源…", { "preview" }) end }) }
        if data and data.canRollback == true then
            table.insert(actions, ui.button({ key = "rollback", text = "回退配置", variant = "outline", enabled = enabled,
                onClick = click(function() prompt, removing = "rollback", nil; render() end) }))
        end
        table.insert(body, ui.row({ gap = 8 }, actions))
    end
    if not data then return end
    table.insert(body, ui.label({ fontSize = 12, color = "on_surface_variant", text = data.external
        and "外部控制器 · 更新仅同步本地配置。选用或应用配置才会热加载。"
        or "选用配置不会启动服务。在线立即应用，离线保存供下次启动。" }))
    local rows = {}
    for _, profile in ipairs(data.profiles) do table.insert(rows, profileCard(profile, data.external)) end
    if #rows == 0 then
        table.insert(rows, ui.label({ text = "暂无本地订阅，请先复制订阅链接。", textAlign = "center" }))
    end
    table.insert(body, ui.scroll({ key = "profiles", flexGrow = 1, gap = 8, align = "stretch" }, rows))
end

local function summary(snapshot)
    local status = snapshot.status
    if status.state == "disabled" then return "TUN 未开启 · 可预选节点" end
    if status.state == "direct" then return "直连模式 · 可预选节点" end
    local prefix = snapshot.mode == "rule" and "主策略" or "当前节点"
    return `{prefix} · {status.node or "未使用代理节点"}`
end

function render()
    frame += 1
    rendering = true
    local profiles = tab == "subscription"
    local snapshot = not profiles and data
    local status = profiles and (loading and "正在读取本地订阅…" or "本地订阅")
        or (snapshot and summary(snapshot) or (loading and "正在读取 Mihomo 状态…" or "可在订阅页离线管理配置"))
    local checkingPower = pendingPower and (loading or service == "activating" or service == "deactivating")
    local failure = not checkingPower and (problem or readError or (service == "failed" and "服务启动失败，请检查配置后手动启动"))
    if checkingPower then status = "正在确认代理服务状态…" end
    local function retry()
        problem, confirming, notice, removing, preview, pendingPower = nil, false, nil, nil, nil, nil
        refresh(true)
    end
    local body = {
        ui.row({ gap = 7, align = "center" }, {
            ui.glyph({ name = snapshot and snapshot.status.state == "active" and "shield-check" or "cat", size = 21, color = "primary" }),
            ui.label({ text = "Mihomo", fontWeight = "bold", fontSize = 17, flexGrow = 1 }),
            ui.label({ text = profiles and (data and `{#data.profiles} 个订阅` or "") or `↓ {downRate}   ↑ {upRate}`, fontSize = 12 }),
            ui.button({ glyph = "refresh", tooltip = "刷新", enabled = not busy, variant = "ghost",
                onClick = retry }),
            ui.button({ glyph = "x", variant = "ghost", onClick = function() panel.close() end }),
        }),
        serviceRow(),
    }
    if prompt == "secret" then
        table.insert(body, ui.row({ gap = 6, align = "center" }, {
            ui.label({ text = "敏感密钥，仅限粘贴一次，请勿分享", flexGrow = 1, color = "warning", fontSize = 12 }),
            ui.button({ key = "copy-cancel", text = "取消", controlSize = "sm", variant = "ghost",
                onClick = click(function() prompt = nil; render() end) }),
            ui.button({ key = "copy-confirm", text = "确认复制", controlSize = "sm",
                onClick = click(function() act("正在复制 API 密钥…", { "copy-secret" }) end) }),
        }))
    end
    if failure and not busy then
        table.insert(body, ui.row({ gap = 6, align = "center" }, {
            ui.label({ text = failure, color = "error", maxLines = 2, maxWidth = 335, flexGrow = 1 }),
            ui.button({ text = "重试读取", controlSize = "sm", variant = "outline", onClick = retry }),
        }))
    else
        table.insert(body, ui.label({ text = busy or notice or status,
            color = (busy or notice) and "primary" or "on_surface_variant", maxLines = 2 }))
    end
    if snapshot then table.insert(body, controls(snapshot)) end
    table.insert(body, ui.row({ gap = 6, align = "center" }, {
            ui.button({ text = "代理节点", glyph = "world", flexGrow = 1, enabled = not busy,
                variant = tab == "nodes" and "secondary" or "ghost", onClick = function() showTab("nodes") end }),
            ui.button({ text = snapshot and `连接 · {snapshot.count}` or "连接", glyph = "activity", flexGrow = 1, enabled = not busy,
                variant = tab == "connections" and "secondary" or "ghost", onClick = function() showTab("connections") end }),
            ui.button({ text = "订阅", glyph = "rss", flexGrow = 1, enabled = not busy,
                variant = tab == "subscription" and "secondary" or "ghost", onClick = function() showTab("subscription") end }),
        }))
    if profiles then subscriptionView(body)
    elseif snapshot and snapshot.nodes then nodeList(body, snapshot)
    elseif snapshot then connectionList(body, snapshot) end
    panel.render(ui.column({ gap = 10, flexGrow = 1, align = "stretch" }, body))
    rendering = false
end

function onOpen(_context)
    opened = true
    render()
    refresh(true)
end

function onClose()
    revision += 1
    opened, loading, confirming = false, false, false
    service, readError, prompt = nil, nil, nil
    preview, removing, notice = nil, nil, nil
    data, problem, pendingPower = nil, nil, nil
    tab, group, search, page = "nodes", "", "", 1
    downRate, upRate = "—", "—"
end

function update()
    -- Also follow transient service states when started/stopped from subscriptions.
    if tab ~= "subscription" or pendingPower or service == "activating" or service == "deactivating" then refresh(false) end
end

render()
