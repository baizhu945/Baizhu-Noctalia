--!nonstrict
-- V4 MediaMini-style secondary-click menu.

local mprisPlayerInterface = "org.mpris.MediaPlayer2.Player"
local isOpen = false
local target

local function run(action)
    noctalia.runAsync({ "noctalia", "msg", "media", action }, function(result)
        if result.exitCode ~= 0 then
            noctalia.notifyError("Media", noctalia.string.trim(result.stderr or "Media action failed"))
        end
    end)
    panel.close()
end

local function draw(media)
    local capabilities = target or {}
    local function skip(action, capability)
        local active = noctalia.mediaPlayer()
        if isOpen and active and target == capabilities and target[capability]
            and active.busName == target.busName and active.trackId == target.trackId then
            run(action)
        end
    end
    local hasPlayer = media ~= nil
    local playing = hasPlayer and media.status == "Playing"
    local title = hasPlayer and ((media.title or "") ~= "" and media.title or media.identity) or "没有媒体播放器"

    panel.render(ui.column({ gap = 8, padding = 10, align = "stretch" }, {
        ui.row({ gap = 8, align = "center" }, {
            ui.glyph({ name = "music", size = 20, color = "primary" }),
            ui.label({ text = title, fontWeight = "bold", flexGrow = 1, maxLines = 1 }),
            ui.button({ glyph = "x", variant = "ghost", onClick = function() panel.close() end }),
        }),
        ui.button({ glyph = playing and "player-pause" or "player-play", text = playing and "暂停" or "播放", enabled = hasPlayer, contentAlign = "start", onClick = function() run("toggle") end }),
        ui.button({ glyph = "player-skip-back", text = "上一首", enabled = capabilities.previous == true, contentAlign = "start", onClick = function() skip("previous", "previous") end }),
        ui.button({ glyph = "player-skip-forward", text = "下一首", enabled = capabilities.next == true, contentAlign = "start", onClick = function() skip("next", "next") end }),
        ui.button({ glyph = "settings", text = "小组件设置", variant = "ghost", contentAlign = "start", onClick = function()
            panel.close()
            noctalia.runAsync({ "noctalia", "msg", "settings-open-widget", "main", "media-mini" })
        end }),
    }))
end

local function readCapabilities(result)
    if result.exitCode ~= 0 then return false, false end
    local reply = noctalia.json.decode(result.stdout or "")
    local properties = type(reply) == "table" and reply.type == "a{sv}"
        and type(reply.data) == "table" and reply.data[1]
    if type(properties) ~= "table" then return false, false end
    local function isTrue(property)
        local variant = properties[property]
        return type(variant) == "table" and variant.type == "b" and variant.data == true
    end
    return isTrue("CanGoPrevious"), isTrue("CanGoNext")
end

local function refresh(media)
    local busName = media and media.busName
    if not busName or busName == "" then
        target = nil
    elseif not target or busName ~= target.busName or media.trackId ~= target.trackId then
        target = { busName = busName, trackId = media.trackId }
    end
end

function update()
    if not isOpen then return end
    local media = noctalia.mediaPlayer()
    refresh(media)

    -- Use Noctalia's selected player (including pin/blacklist), not another
    -- player's ordering. Stock mediaPlayer() does not expose skip capabilities.
    local request = target
    if not request or request.pending then
        draw(media)
        return
    end
    request.pending = noctalia.runAsync({
        "busctl", "--user", "--json=short", "--auto-start=no", "--timeout=750ms",
        "call", request.busName, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties",
        "GetAll", "s", mprisPlayerInterface,
    }, function(result)
        if not isOpen or request ~= target then return end
        request.pending = false
        local current = noctalia.mediaPlayer()
        refresh(current)
        if request == target then
            local previous, next = readCapabilities(result)
            if (request.previous == true) == previous and (request.next == true) == next then return end
            request.previous, request.next = previous, next
        end
        draw(current)
    end, 1000)
    if not request.pending then request.previous, request.next = false, false end
    draw(media)
end

function onOpen(_context)
    isOpen = true
    target = nil
    update()
end

function onClose()
    isOpen = false
    target = nil
end

noctalia.setUpdateInterval(1000)
draw(noctalia.mediaPlayer())
