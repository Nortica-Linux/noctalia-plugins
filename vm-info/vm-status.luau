--!nonstrict

local PANEL_ID = "foelkdavid/vm-info:details"
local REFRESH_INTERVAL_MS = 15000

local CONNECTIONS = {
    { uri = "qemu:///system", label = "system" },
    { uri = "qemu:///session", label = "session" },
}

local STATE_RUNNING = 1
local STATE_BLOCKED = 2
local STATE_PAUSED = 3
local STATE_CRASHED = 6

local snapshot = {
    available = 0,
    total = 0,
    running = 0,
    paused = 0,
    crashed = 0,
    perConnection = {},
}

local busy = false

local function trim(value)
    return noctalia.string.trim(value or "")
end

local function parseStates(stdout)
    local states = {}
    local currentName = nil

    for line in (stdout or ""):gmatch("[^\r\n]+") do
        local text = trim(line)
        local name = text:match("^Domain:%s*'(.+)'$")

        if name ~= nil then
            currentName = name
        elseif currentName ~= nil then
            local state = text:match("^state%.state=(%d+)$")
            if state ~= nil then
                table.insert(states, {
                    name = currentName,
                    state = tonumber(state) or 0,
                })
            end
        end
    end

    return states
end

local function statusColor()
    if snapshot.available == 0 then
        return "error"
    end

    if snapshot.crashed > 0 then
        return "error"
    end

    if snapshot.paused > 0 then
        return "secondary"
    end

    if snapshot.running > 0 then
        return "primary"
    end

    return "outline"
end

local function tooltipText()
    if snapshot.available == 0 then
        return "VM Info: libvirt unavailable"
    end

    local lines = {
        string.format("VMs: %d running / %d total", snapshot.running, snapshot.total),
    }

    for _, connection in ipairs(CONNECTIONS) do
        local count = snapshot.perConnection[connection.label]
        if count ~= nil then
            table.insert(lines, string.format("%s: %d", connection.label, count))
        end
    end

    return table.concat(lines, "\n")
end

local function render()
    barWidget.setGlyph("server")
    barWidget.setGlyphColor(statusColor())
    barWidget.setText("")
    barWidget.setTooltip(tooltipText())
end

local function rebuild(results)
    local nextSnapshot = {
        available = 0,
        total = 0,
        running = 0,
        paused = 0,
        crashed = 0,
        perConnection = {},
    }

    for index, connection in ipairs(CONNECTIONS) do
        local result = results[index]

        if result ~= nil and result.exitCode == 0 and not result.timedOut then
            nextSnapshot.available += 1

            local states = parseStates(result.stdout)
            nextSnapshot.perConnection[connection.label] = #states
            nextSnapshot.total += #states

            for _, domain in ipairs(states) do
                if domain.state == STATE_RUNNING or domain.state == STATE_BLOCKED then
                    nextSnapshot.running += 1
                elseif domain.state == STATE_PAUSED then
                    nextSnapshot.paused += 1
                elseif domain.state == STATE_CRASHED then
                    nextSnapshot.crashed += 1
                end
            end
        end
    end

    snapshot = nextSnapshot
    render()
end

local function refresh()
    if busy then
        return
    end

    busy = true

    local results = {}
    local pending = #CONNECTIONS

    local function completed()
        pending -= 1
        if pending == 0 then
            busy = false
            rebuild(results)
        end
    end

    for index, connection in ipairs(CONNECTIONS) do
        local accepted = noctalia.runAsync({
            "virsh", "-c", connection.uri,
            "domstats", "--raw", "--state",
        }, function(result)
            results[index] = result
            completed()
        end)

        if not accepted then
            results[index] = {
                exitCode = 1,
                timedOut = false,
                stdout = "",
                stderr = "could not start virsh",
            }
            completed()
        end
    end
end

function onClick()
    noctalia.togglePanel(PANEL_ID)
end

function update()
    noctalia.setUpdateInterval(REFRESH_INTERVAL_MS)
    refresh()
end
