--!nonstrict
-- V5 port of V4 Modules/Bar/Widgets/MediaMini.qml with selectable spectrum styles.
-- The spectrum is layered behind the complete content lane; the album image is
-- inset inside a two-pixel track/progress ring instead of using V5's flat fill.

local spectrum = require("./spectrum.luau")
local contentWidth = math.clamp(math.floor(tonumber(noctalia.getConfig("content_width")) or 135), 80, 220)
-- V4's spectrumMirrored=false selects 64 PwAudioSpectrum bands.
local spectrumBands = math.clamp(math.floor(tonumber(noctalia.getConfig("audio_spectrum_bands")) or 64), 8, 64)
local contentHeight = 25
local spectrumWidth = contentWidth - 6
local spectrumHeight = contentHeight - 6
local artSize = 19
local progressWidth = 2
local values = {}
local activeSpectrum
local lastCsv
local lastDraw
local spectrumNode
local wasVisible
local render
local artUrl = ""
local artPath = ""
local artGeneration = 0
local dataDir = noctalia.pluginDataDir() or "/tmp"

local function displayTitle(info)
    local title = info.title or ""
    local artist = table.concat(info.artists or {}, ", ")
    if title ~= "" and artist ~= "" then return `{title} - {artist}` end
    if title ~= "" then return title end
    if artist ~= "" then return artist end
    return info.identity or ""
end

local function projectedProgress(info)
    if info.lengthMs <= 0 then return 0 end
    -- The native snapshot already projects position to the time of this call.
    return math.clamp(info.positionMs / info.lengthMs, 0, 1)
end

local function requestArtwork(url)
    if url == artUrl then return end
    artUrl = url or ""
    artGeneration += 1
    local generation = artGeneration
    artPath = ""

    if artUrl == "" then return end
    if artUrl:sub(1, 7) == "file://" then
        artPath = noctalia.string.urlDecode(artUrl:sub(8))
        return
    end
    if artUrl:sub(1, 1) == "/" or artUrl:sub(1, 2) == "~/" then
        artPath = noctalia.expandPath(artUrl)
        return
    end
    if artUrl:match("^https?://") == nil then return end

    local destination = `{dataDir}/artwork-{generation}.img`
    noctalia.download(artUrl, destination, function(ok)
        if generation ~= artGeneration then
            if ok then noctalia.removeFile(destination) end
            return
        end
        if ok then
            artPath = destination
            render()
        end
    end)
end

local function artworkNode(progress)
    local center
    if artPath ~= "" and noctalia.fileExists(artPath) then
        center = ui.row({ width = artSize, height = artSize, justify = "center", align = "center" }, {
            ui.image({
                key = `art-{artGeneration}`,
                path = artPath,
                width = artSize - progressWidth * 4,
                height = artSize - progressWidth * 4,
                radius = (artSize - progressWidth * 4) / 2,
                fit = "cover",
            }),
        })
    else
        center = ui.row({ width = artSize, height = artSize, justify = "center", align = "center" }, {
            ui.glyph({ name = "disc", size = artSize - progressWidth * 4, color = "on_surface_variant" }),
        })
    end

    return ui.row({ width = artSize, height = artSize, gap = -artSize, align = "center" }, {
        ui.ring({
            key = "progress",
            width = artSize,
            height = artSize,
            thickness = progressWidth,
            progress = progress,
            fill = "primary",
            track = "on_surface/0.4",
        }),
        center,
    })
end

local function nativeSpectrum(samples)
    -- V5's scrolling graph uses the first two samples for left-edge history.
    -- Pad them with the first band so the whole spectrum is plotted.
    local padded = { samples[1], samples[1] }
    table.move(samples, 1, #samples, 3, padded)
    return ui.graph({
        key = "native-spectrum",
        width = spectrumWidth,
        height = spectrumHeight,
        values = padded,
        color = "primary",
        lineWidth = 1.5,
        fillOpacity = 0.2,
        opacity = 0.4,
    })
end

local function waveSpectrum(samples)
    local count = #samples
    local columns = table.create(spectrumWidth)
    for x = 1, spectrumWidth do
        -- Linear band mapping at the center of each logical pixel. Clamp
        -- neighbor indices and use V4's cubic Hermite tangents (0.25).
        local index = (x - 0.5) / spectrumWidth * (count - 1) + 1
        local i = math.floor(index)
        local t = index - i
        local y0 = samples[math.max(1, i - 1)]
        local y1, y2 = samples[i], samples[i + 1]
        local y3 = samples[math.min(count, i + 2)]
        local m1, m2 = (y2 - y0) * 0.25, (y3 - y1) * 0.25
        local t2 = t * t
        local t3 = t2 * t
        local amplitude = math.clamp(
            (2 * t3 - 3 * t2 + 1) * y1 + (t3 - 2 * t2 + t) * m1
                + (-2 * t3 + 3 * t2) * y2 + (t3 - t2) * m2,
            0, 1
        )
        columns[x] = ui.box({
            key = `sample-{x}`,
            width = 1,
            height = spectrumHeight,
            fill = "primary/0.4",
            -- Center-pivot scaling changes paint, not the retained row's layout.
            scaleY = math.max(amplitude, 0.001),
            opacity = amplitude > 0 and 1 or 0,
        })
    end
    return ui.row({ key = "v4-spectrum", width = spectrumWidth, height = spectrumHeight, gap = 0 }, columns)
end

render = function()
    local media = noctalia.mediaPlayer()
    local visible = media ~= nil
    if visible ~= wasVisible then
        wasVisible = visible
        barWidget.setVisible(visible)
        if not visible then barWidget.clearTooltip() end
    end
    if not media then
        lastDraw, spectrumNode, lastCsv = nil, nil, nil
        if #values > 0 then values = {} end
        return
    end

    requestArtwork(media.artUrl or "")
    local title = displayTitle(media)
    local progress = projectedProgress(media)
    local playing = media.status == "Playing"
    local samples = noctalia.getConfig("audio_spectrum") == true and playing and #values > 1 and values or nil
    local wave = noctalia.getConfig("audio_spectrum_style") == "v4_wave"
    local spectrumChanged = not lastDraw or samples ~= lastDraw.samples or wave ~= lastDraw.wave
    if not spectrumChanged and title == lastDraw.title and playing == lastDraw.playing
        and progress == lastDraw.progress and artPath == lastDraw.artPath and artGeneration == lastDraw.artGeneration then
        return
    end
    if spectrumChanged then
        spectrumNode = samples and (wave and waveSpectrum(samples) or nativeSpectrum(samples)) or nil
    end

    local background = ui.row({
        key = "background-spectrum-wrap",
        width = contentWidth,
        height = contentHeight,
        justify = "center",
        align = "center",
    }, spectrumNode and { spectrumNode } or {})

    local foreground = ui.row({
        key = "foreground",
        width = contentWidth,
        height = contentHeight,
        gap = 6,
        align = "center",
    }, {
        artworkNode(progress),
        ui.label({
            key = "title",
            text = title,
            color = playing and "primary" or "on_surface_variant",
            maxWidth = contentWidth - artSize - 6,
            maxLines = 1,
        }),
    })

    -- Negative gap intentionally overlays the second fixed-width lane on the
    -- first. Flex supports signed gaps; this reproduces V4's z=0 visualizer and
    -- z=1 artwork/title without adding a separate widget to the right.
    barWidget.render(ui.row({ width = contentWidth, height = contentHeight, gap = -contentWidth, align = "center" }, {
        background,
        foreground,
    }))
    if not lastDraw or title ~= lastDraw.title then barWidget.setTooltip(title) end
    lastDraw = {
        title = title, playing = playing, progress = progress,
        artPath = artPath, artGeneration = artGeneration, samples = samples, wave = wave,
    }
end

function update()
    -- The native callback skips unchanged frames. Keep a steady note valid
    -- for DeskVis until the host explicitly reports idle.
    if activeSpectrum then spectrum.publish(activeSpectrum, barWidget.outputName() or "") end
    render()
end

function onAudioSpectrum(valuesCsv, stateCsv)
    -- DeskVis receives the same FFT data, even for audio with no MPRIS
    -- player. Only the MediaMini background is gated on player status.
    activeSpectrum = stateCsv:sub(1, 1) == "1" and valuesCsv ~= "" and valuesCsv or nil
    if activeSpectrum then spectrum.publish(activeSpectrum, barWidget.outputName() or "") end
    local csv = stateCsv == "1,1" and valuesCsv or nil
    if csv == lastCsv then return end
    lastCsv = csv
    values = csv and spectrum.parse(csv, spectrumBands) or {}
    render()
end

function onClick()
    noctalia.runAsync({ "noctalia", "msg", "panel-toggle", "control-center", "media" })
end

function onRightClick()
    noctalia.togglePanel("baizhu/media_mini:menu")
end

noctalia.setUpdateInterval(250)
render()
