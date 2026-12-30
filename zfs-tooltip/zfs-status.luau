--!nonstrict

local PANEL_ID = "foelkdavid/zfs-tooltip:details"
local REFRESH_INTERVAL_MS = 30000

local pools = {}
local hoveredPool = nil
local busy = false

local function healthColor(health)
    if health == "ONLINE" then
        return "primary"
    end

    if health == "DEGRADED" then
        return "secondary"
    end

    return "error"
end

local function openPool(poolName)
    noctalia.state.set("selected_pool", poolName)

    if noctalia.state.get("zpool_panel_open") ~= true then
        noctalia.togglePanel(PANEL_ID)
    end
end

local function poolNode(pool, showUsage)
    local poolName = pool.name
    local children = {
        ui.glyph({
            name = "database",
            size = 16,
            color = healthColor(pool.health),
        }),
    }

    if hoveredPool == poolName then
        table.insert(children, ui.label({
            text = poolName,
            color = "on_surface",
        }))
    end

    if showUsage then
        table.insert(children, ui.label({
            text = pool.capacity,
            color = "on_surface_variant",
        }))
    end

    return ui.row({
        key = poolName,
        gap = 4,
        align = "center",
        onHover = "onPoolHover",
        onClick = function()
            openPool(poolName)
        end,
    }, children)
end

local function render()
    local children = {}
    local showUsage = noctalia.getConfig("show_usage") == true

    for _, pool in ipairs(pools) do
        table.insert(children, poolNode(pool, showUsage))
    end

    if #children == 0 then
        table.insert(children, ui.glyph({
            name = "database",
            size = 16,
            color = "error",
        }))
    end

    local container = barWidget.isVertical() and ui.column or ui.row

    barWidget.render(container({
        gap = 5,
        align = "center",
    }, children))
end

local function parsePools(stdout)
    local result = {}

    for line in (stdout or ""):gmatch("[^\r\n]+") do
        local name, health, capacity =
            line:match("^%s*(%S+)%s+(%S+)%s+(%S+)%s*$")

        if name ~= nil and health ~= nil and capacity ~= nil then
            table.insert(result, {
                name = name,
                health = health,
                capacity = capacity,
            })
        end
    end

    return result
end

local function refresh()
    if busy then
        return
    end

    busy = true

    local accepted = noctalia.runAsync(
        { "zpool", "list", "-H", "-o", "name,health,capacity" },
        function(result)
            busy = false

            if result.timedOut or result.exitCode ~= 0 then
                pools = {}
            else
                pools = parsePools(result.stdout)
            end

            render()
        end
    )

    if not accepted then
        busy = false
        pools = {}
        render()
    end
end

function onPoolHover(state, key)
    if state == "true" then
        hoveredPool = key
    elseif hoveredPool == key then
        hoveredPool = nil
    end

    render()
end

function onConfigChanged(key)
    if key == "show_usage" then
        render()
    end
end

function update()
    noctalia.setUpdateInterval(REFRESH_INTERVAL_MS)
    refresh()
end
