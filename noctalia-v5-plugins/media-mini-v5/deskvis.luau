--!nonstrict
-- Draw DeskVis using the exact native spectrum frames shared by MediaMini.
local spectrum = require("./spectrum.luau")
local width, height = 810, 120
local mirrored = noctalia.getConfig("mirrored") == true
local reversed = noctalia.getConfig("reversed") == true
local centered = noctalia.getConfig("centered") == true
local showWhenIdle = noctalia.getConfig("show_when_idle") == true
local baseColor = noctalia.getConfig("color_1") or "primary"
local tipColor = noctalia.getConfig("color_2") or "secondary"

local cacheHome = noctalia.getenv("XDG_CACHE_HOME")
if not cacheHome or cacheHome == "" then
    cacheHome = (noctalia.getenv("HOME") or "~") .. "/.cache"
end
local cacheDir = cacheHome .. "/noctalia/deskvis-v5"
local cacheReady = noctalia.mkdirAll(cacheDir)
local gradientPath = nil
local nextPaletteCheck = 0

local function rgba(spec, fallback)
    local hex, alpha = spec:match("^(#[%x][%x][%x][%x][%x][%x])([%x]*)$")
    if hex and (#alpha == 0 or #alpha == 2) then
        return hex:lower(), #alpha == 2 and tonumber(alpha, 16) / 255 or 1
    end
    local role, opacity = spec:match("^([%w_]+)/([%d.]+)$")
    local value = noctalia.getColor(role or spec) or noctalia.getColor(fallback) or "#ffffff"
    return value:lower(), math.clamp(tonumber(opacity) or 1, 0, 1)
end

local function updatePalette(now)
    if not cacheReady or now < nextPaletteCheck then return end
    nextPaletteCheck = now + 1
    local base, baseAlpha = rgba(baseColor, "primary")
    local tip, tipAlpha = rgba(tipColor, "secondary")
    local baseByte = math.floor(baseAlpha * 255 + 0.5)
    local tipByte = math.floor(tipAlpha * 0.75 * 255 + 0.5)
    local path = string.format("%s/bar-%s%02x-%s%02x.svg", cacheDir, base:sub(2), baseByte, tip:sub(2), tipByte)
    if path == gradientPath then return end
    if not noctalia.fileExists(path) then
        local svg = string.format([=[<svg xmlns="http://www.w3.org/2000/svg" width="8" height="128" viewBox="0 0 8 128">
<defs><linearGradient id="bar" x1="0" x2="0" y1="0" y2="1">
<stop offset="0" stop-color="%s" stop-opacity="%.5f"/>
<stop offset="1" stop-color="%s" stop-opacity="%.5f"/>
</linearGradient></defs><path d="M0 0H8V128H0Z" fill="url(#bar)"/></svg>]=], tip, tipByte / 255, base, baseByte / 255)
        if not noctalia.writeFile(path, svg) then return end
    end
    gradientPath = path
end

local lastCsv, samples = nil, {}
local paintedHeights = nil
local paintedOpacity, paintedPath = nil, nil

function update()
    -- Pull the most recent frame rather than queueing a render per callback.
    local frame = noctalia.state.get(spectrum.key)
    local now = os.clock()
    local age = frame and now - frame.time or math.huge
    local audible = age < spectrum.expiry
    local opacity = showWhenIdle and 1 or math.clamp((spectrum.expiry - age) / 0.3, 0, 1)
    if opacity == 0 then
        if paintedOpacity ~= 0 then
            desktopWidget.setVisible(false)
            if not paintedHeights then desktopWidget.render(ui.row({ width = width, height = height })) end
            paintedOpacity = 0
        end
        return
    end

    if audible and frame.csv ~= lastCsv then
        lastCsv, samples = frame.csv, spectrum.parse(frame.csv)
    end
    local bands = #samples > 0 and #samples or 64
    local barCount = mirrored and bands * 2 or bands
    local barWidth = width / (barCount + (barCount - 1) * 0.4)
    updatePalette(now)
    local nextHeights = table.create(barCount)
    local changed = not paintedHeights or #paintedHeights ~= barCount
        or paintedOpacity ~= opacity or paintedPath ~= gradientPath
    for i = 1, barCount do
        local band = mirrored and (i <= bands and bands + 1 - i or i - bands) or i
        if reversed then band = bands + 1 - band end
        -- No second gain, normalization, or FFT: this is the same amplitude
        -- that drives the MediaMini wave, mapped to the desktop tile's size.
        local amplitude = (audible and samples[band]) or 0
        local h = math.max(1, math.floor(amplitude * height + 0.5))
        nextHeights[i] = h
        changed = changed or paintedHeights[i] ~= h
    end
    if not changed then return end

    local bars = table.create(barCount)
    for i, h in ipairs(nextHeights) do
        -- Paint-only transforms keep the row and shared SVG decode size fixed.
        local props = {
            key = "band-" .. i, width = barWidth, height = height,
            scaleY = h / height, translateY = centered and 0 or (height - h) / 2,
        }
        if gradientPath then
            props.path, props.fit = gradientPath, "stretch"
            bars[i] = ui.image(props)
        else
            props.fill = baseColor
            bars[i] = ui.box(props)
        end
    end
    desktopWidget.setVisible(true)
    desktopWidget.render(ui.row({ width = width, height = height, gap = barWidth * 0.4, opacity = opacity }, bars))
    paintedHeights, paintedOpacity, paintedPath = nextHeights, opacity, gradientPath
end

noctalia.setUpdateInterval(25)
