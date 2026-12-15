--!nonstrict
-- The native bar callback supplies mono spectrum frames ordered low to high.
local spectrum = { key = "native-spectrum-frame", expiry = 0.7 }

function spectrum.parse(csv, limit)
    local samples = {}
    for value in csv:gmatch("[^,]+") do
        samples[#samples + 1] = math.clamp(tonumber(value) or 0, 0, 1)
        if limit and #samples == limit then break end
    end
    return samples
end

function spectrum.publish(csv, output)
    -- A widget may be instantiated on multiple outputs. Lease the stream to
    -- one instance so consumers never alternate between listener histories.
    local now = os.clock()
    local current = noctalia.state.get(spectrum.key)
    if current then
        local age = now - current.time
        if current.output ~= output and age <= 0.4 then return end
        if current.output == output and current.csv == csv and age < 0.1 then return end
    end
    noctalia.state.set(spectrum.key, { time = now, output = output, csv = csv })
end

return spectrum
