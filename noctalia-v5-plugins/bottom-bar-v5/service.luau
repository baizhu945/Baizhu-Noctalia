--!nonstrict
-- Shared backend for the secondary Noctalia bottom bar.

noctalia.setUpdateInterval(1000)

local color = require("./color_common.luau")
local pluginDir = noctalia.pluginDir() or ""
local powerScript = pluginDir .. "/power-info.sh"
local stateRoot = noctalia.getenv("XDG_STATE_HOME")
if stateRoot == nil or stateRoot == "" then stateRoot = noctalia.expandPath("~/.local/state") end
local pickerStateDir = stateRoot .. "/noctalia/bottom_bar"
local pickerStatePath = pickerStateDir .. "/colors.json"
local powerPending = false
local pickerPending = false
local profilePending = false
local tick = 0

local powerStatus = {
    available = false,
    watts = "N/A",
    watts_value = 0,
    capacity = 0,
    status = "Unavailable",
    energy_now = 0,
    energy_full = 0,
    time_seconds = 0,
    profile = "unknown",
}
local pickerStatus = { busy = false, last = "", history = {} }
local mirrors = {}

local function shellQuote(value)
    return "'" .. tostring(value):gsub("'", [["'"']]) .. "'"
end

local function publishPower()
    noctalia.state.set("power-status", powerStatus)
end

local function publishPicker()
    noctalia.state.set("picker-status", pickerStatus)
end

local function publishMirrors()
    local active = {}
    for _, mirror in ipairs(mirrors) do
        if mirror.pid then
            table.insert(active, { pid = mirror.pid, source = mirror.source, target = mirror.target })
        end
    end
    noctalia.state.set("mirror-status", { mirrors = active, count = #active })
end

local function refreshPower()
    if powerPending or pluginDir == "" then return end
    powerPending = true
    noctalia.runAsync({ "bash", powerScript }, function(result)
        powerPending = false
        if result.exitCode ~= 0 then
            powerStatus.available = false
            powerStatus.watts = "N/A"
            publishPower()
            return
        end

        local decoded = noctalia.json.decode(result.stdout or "")
        if type(decoded) == "table" then
            decoded.profile = powerStatus.profile
            powerStatus = decoded
        end
        publishPower()
    end)
end

local function refreshProfile()
    if profilePending then return end
    profilePending = true
    noctalia.runAsync({ "powerprofilesctl", "get" }, function(result)
        profilePending = false
        if result.exitCode == 0 then
            powerStatus.profile = noctalia.string.trim(result.stdout or "")
            publishPower()
        end
    end)
end

local function savePickerState()
    noctalia.mkdirAll(pickerStateDir)
    local encoded = noctalia.json.encode({ last = pickerStatus.last, history = pickerStatus.history }, true)
    if encoded ~= nil then noctalia.writeFile(pickerStatePath, encoded) end
end

local function loadPickerState()
    local raw = noctalia.readFile(pickerStatePath)
    if raw == nil or raw == "" then return end
    local decoded = noctalia.json.decode(raw)
    if type(decoded) ~= "table" then return end
    local last = color.normalize(decoded.last)
    pickerStatus.last = last or ""
    pickerStatus.history = {}
    if type(decoded.history) == "table" then
        for _, value in ipairs(decoded.history) do
            local normalized = color.normalize(value)
            if normalized ~= nil and #pickerStatus.history < 8 then
                table.insert(pickerStatus.history, normalized)
            end
        end
    end
end

local function rememberColor(value)
    local normalized = color.normalize(value)
    if normalized == nil then return end
    local history = { normalized }
    for _, previous in ipairs(pickerStatus.history) do
        if previous ~= normalized and #history < 8 then table.insert(history, previous) end
    end
    pickerStatus.last = normalized
    pickerStatus.history = history
    savePickerState()
end

local function pickColor(reopenPanel, copyResult)
    if pickerPending then return end
    if not noctalia.commandExists("hyprpicker") then
        noctalia.notifyError("Color Picker", "hyprpicker is not installed")
        return
    end
    pickerPending = true
    pickerStatus.busy = true
    publishPicker()
    noctalia.runAsync({ "hyprpicker", "--format=hex", "--lowercase-hex", "--no-fancy" }, function(result)
        pickerPending = false
        pickerStatus.busy = false
        if result.exitCode == 0 then
            local selected = color.normalize(result.stdout or "")
            if selected ~= nil then
                rememberColor(selected)
                if copyResult then
                    noctalia.copyToClipboard(selected, "text/plain")
                    noctalia.notify("Color Picker", `{selected} copied to the clipboard`)
                end
            end
        end
        publishPicker()
        if reopenPanel then
            noctalia.runAsync({ "noctalia", "msg", "panel-open", "baizhu/bottom_bar:color-picker-panel" })
        end
    end)
end

local function clearPickerHistory()
    pickerStatus.last = ""
    pickerStatus.history = {}
    savePickerState()
    publishPicker()
end

local function signalMirror(mirror)
    if mirror.stopping or not mirror.pid then return end
    mirror.stopping = true
    if not noctalia.runAsync({ "sh", "-c", 'kill -TERM "$1"', "display-mirror", mirror.pid }) then
        mirror.stopping = false
        noctalia.notifyError("复制显示", "无法停止 wl-mirror")
    end
end

local function startMirror(source, target)
    if type(source) ~= "string" or source == "" or type(target) ~= "string" or target == "" then
        noctalia.notifyError("复制显示", "缺少来源或目标显示器")
        return
    end
    if source == target then
        noctalia.notifyError("复制显示", "不能将显示器镜像到自身")
        return
    end
    if not noctalia.commandExists("wl-mirror") then
        noctalia.notifyError("复制显示", "未安装 wl-mirror")
        return
    end
    for _, mirror in ipairs(mirrors) do
        if mirror.target == target or mirror.target == source or mirror.source == target then
            noctalia.notifyError("复制显示", "所选显示器已有冲突的镜像，请先停止它")
            return
        end
    end

    -- Keep the child attached to the plugin runtime. wl-mirror asks xdg-shell
    -- for fullscreen on the named output; no change to monitor focus is needed.
    local mirror = { source = source, target = target }
    table.insert(mirrors, mirror)
    local command = `wl-mirror --fullscreen-output {shellQuote(target)} -- {shellQuote(source)} 2>&1 & pid=$!; printf 'mirror-pid:%s\\n' "$pid"; wait "$pid" 2>/dev/null; printf 'mirror-exit:%s\\n' "$?"`
    if not noctalia.runStream(command, function(line)
        local pid = line:match("^mirror%-pid:([1-9]%d*)$")
        local exitCode = line:match("^mirror%-exit:(%d+)$")
        if pid then
            mirror.pid = pid
            publishMirrors()
            if mirror.stopRequested then signalMirror(mirror) end
        elseif exitCode then
            local index = table.find(mirrors, mirror)
            if index then table.remove(mirrors, index) end
            publishMirrors()
            if exitCode ~= "0" and not mirror.stopping then
                noctalia.notifyError("复制显示", mirror.detail or `wl-mirror 已退出（状态 {exitCode}）`)
            end
        elseif line ~= "" then
            mirror.detail = line
        end
    end) then
        table.remove(mirrors, #mirrors)
        noctalia.notifyError("复制显示", "无法启动 wl-mirror")
    end
end

local function stopMirror(pid)
    for _, mirror in ipairs(mirrors) do
        if mirror.pid and mirror.pid == tostring(pid) then signalMirror(mirror) end
    end
end

local function stopAllMirrors()
    for _, mirror in ipairs(mirrors) do
        mirror.stopRequested = true
        signalMirror(mirror)
    end
end

noctalia.state.watch("picker-command", function(payload)
    if type(payload) ~= "table" then return end
    if payload.action == "pick-instant" then
        pickColor(false, true)
    elseif payload.action == "pick-modal" then
        pickColor(true, false)
    elseif payload.action == "remember" then
        rememberColor(payload.color)
        publishPicker()
    elseif payload.action == "clear" then
        clearPickerHistory()
    end
end)

noctalia.state.watch("mirror-command", function(payload)
    if type(payload) ~= "table" then return end
    local action = payload.action
    if action == "start" then
        startMirror(payload.source, payload.target)
    elseif action == "stop" then
        stopMirror(payload.pid)
    elseif action == "stop-all" then
        stopAllMirrors()
    end
end)

function onIpc(event, _payload)
    if event == "pick" then
        pickColor(false, true)
    elseif event == "pick-modal" then
        pickColor(true, false)
    elseif event == "clear-colors" then
        clearPickerHistory()
    end
end

function update()
    tick += 1
    refreshPower()
    if tick % 5 == 0 then refreshProfile() end
end

loadPickerState()
publishPower()
publishPicker()
publishMirrors()
refreshPower()
refreshProfile()
