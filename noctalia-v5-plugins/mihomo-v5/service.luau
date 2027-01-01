--!nonstrict
-- All outputs share one reader. Publish only when the displayed state changes.
-- Unlike runAsync, runStream takes a shell command, not an argv array.
local command = "exec mihomoctl watch"
local previous = nil

local function receive(line)
    if line == previous then return end
    local status = noctalia.json.decode(line)
    if type(status) == "table" then
        previous = line
        noctalia.state.set("status", status)
    end
end

if not noctalia.runStream(command, receive) then
    noctalia.state.set("status", { state = "offline" })
end
