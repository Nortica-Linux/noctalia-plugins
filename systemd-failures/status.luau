--!nonstrict
local backend = require("./backend.luau")
local busy = false
local snapshot = nil

local function render()
    local count = snapshot and #snapshot.units or 0
    local unavailable = snapshot and #snapshot.errors or 0
    barWidget.setGlyph("activity")
    barWidget.setGlyphColor(count > 0 and "error" or (unavailable > 0 and "secondary" or "outline"))
    barWidget.setText("")
    local text = "Detecting service manager…"
    if snapshot then
        local name = snapshot.backend == "systemd" and "Systemd" or (snapshot.backend == "runit" and "Runit" or "Services")
        text = string.format("%s: %d service issues", name, count)
        if unavailable > 0 then text = text .. "\nSome service states could not be checked" end
    end
    barWidget.setTooltip(text)
end

function onClick()
    noctalia.togglePanel("foelkdavid/systemd-failures:details")
end

function update()
    noctalia.setUpdateInterval(10000)
    render()
    if busy then return end
    busy = true
    backend.list(function(result)
        snapshot = result
        busy = false
        render()
    end)
end
