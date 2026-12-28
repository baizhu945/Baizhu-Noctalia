--!nonstrict
-- Prefer Wayland output management. wl_output (via Noctalia) is read-only.

local backend = {}

local function sortOutputs(outputs)
    table.sort(outputs, function(a, b) return a.name < b.name end)
    return outputs
end

local function readOnlyOutputs()
    local outputs = {}
    for _, info in ipairs(noctalia.outputs()) do
        if info.name and info.name ~= "" then
            table.insert(outputs, {
                name = info.name,
                label = info.description ~= "" and info.description or info.name,
                enabled = true,
                scale = info.scaleFactor or info.scale,
                modes = {},
            })
        end
    end
    return sortOutputs(outputs)
end

local function decodeOutputs(text)
    if not text:match("^%s*%[") then return nil end
    local decoded = noctalia.json.decode(text)
    if type(decoded) ~= "table" then return nil end
    local outputs = {}
    for _, info in ipairs(decoded) do
        if type(info) ~= "table" or type(info.name) ~= "string" or info.name == "" or type(info.enabled) ~= "boolean" then
            return nil
        end
        local model = type(info.model) == "string" and info.model or ""
        local serial = type(info.serial) == "string" and info.serial or ""
        local output = {
            name = info.name,
            label = model ~= "" and model or info.name,
            model = model,
            serial = serial,
            enabled = info.enabled,
            scale = tonumber(info.scale),
            position = info.position,
            transform = type(info.transform) == "string" and info.transform or nil,
            modes = {},
        }
        if type(info.modes) == "table" then
            for _, mode in ipairs(info.modes) do
                if type(mode) == "table" and type(mode.width) == "number" and type(mode.height) == "number" and type(mode.refresh) == "number" then
                    -- wlr-randr emits Hz as a float derived from integer millihertz.
                    -- Round to millihertz before sending the mode back to the tool.
                    table.insert(output.modes, {
                        width = mode.width,
                        height = mode.height,
                        refresh = math.round(mode.refresh * 1000) / 1000,
                    })
                    if mode.current == true then output.currentMode = #output.modes - 1 end
                end
            end
        end
        table.insert(outputs, output)
    end
    return sortOutputs(outputs)
end

function backend.read(callback)
    local function fallback(reason)
        callback(readOnlyOutputs(), false, reason)
    end
    if not noctalia.commandExists("wlr-randr") then
        fallback("未安装 wlr-randr")
        return
    end
    if not noctalia.runAsync({ "wlr-randr", "--json" }, function(result)
        local outputs = result.exitCode == 0 and not result.stdoutTruncated and decodeOutputs(result.stdout or "")
        if outputs then
            callback(outputs, true, nil)
        else
            local detail = noctalia.string.trim(result.stderr or "")
            if detail:find("doesn't support wlr-output-management", 1, true) then
                fallback("当前合成器未提供 wlr-output-management 协议")
            else
                fallback(detail ~= "" and detail or "wlr-randr 未返回有效的显示器信息")
            end
        end
    end) then
        fallback("无法启动 wlr-randr")
    end
end

function backend.apply(outputName, args, callback)
    local command = { "wlr-randr", "--output", outputName }
    for _, arg in ipairs(args) do table.insert(command, arg) end
    if not noctalia.runAsync(command, function(result)
        local detail = noctalia.string.trim(result.stderr or "")
        callback(result.exitCode == 0, detail ~= "" and detail or "合成器未接受显示设置")
    end) then
        callback(false, "无法启动 wlr-randr")
    end
end

return backend
