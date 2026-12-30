--!nonstrict
local PANEL_ID = "nortica/zfs-info:details"
local REFRESH_MS = 30000

local busy = false
local loaded = false
local pools = {}
local hoveredPool = nil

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
  local open = noctalia.state.get("panel_open") == true
  local current = noctalia.state.get("selected_pool")
  noctalia.state.set("selected_pool", poolName)
  if not open or current == poolName then
    noctalia.togglePanel(PANEL_ID)
  end
end

local function poolNode(pool, showUsage)
  local name = pool.name
  local children = {
    ui.glyph({ name = "database", size = 16, color = healthColor(pool.health) }),
  }

  if hoveredPool == name then
    table.insert(children, ui.label({ text = name, color = "on_surface" }))
  end
  if showUsage then
    table.insert(children, ui.label({ text = pool.capacity, color = "on_surface_variant" }))
  end

  return ui.row({
    key = name,
    gap = 4,
    align = "center",
    onHover = "onPoolHover",
    onClick = function()
      openPool(name)
    end,
  }, children)
end

local function tooltipText()
  if not loaded then
    return noctalia.tr("tooltip.checking")
  end
  if #pools == 0 then
    return noctalia.tr("tooltip.unavailable")
  end
  local lines = {}
  for _, pool in ipairs(pools) do
    table.insert(lines, string.format("%s: %s (%s)", pool.name, pool.health, pool.capacity))
  end
  return table.concat(lines, "\n")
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
      color = loaded and "error" or "outline",
    }))
  end

  local container = barWidget.isVertical() and ui.column or ui.row
  barWidget.render(container({ gap = 5, align = "center" }, children))
  barWidget.setTooltip(tooltipText())
end

local function parsePools(stdout)
  local result = {}
  for line in (stdout or ""):gmatch("[^\r\n]+") do
    local name, health, capacity = line:match("^%s*(%S+)%s+(%S+)%s+(%S+)%s*$")
    if name and health and capacity then
      table.insert(result, { name = name, health = health, capacity = capacity })
    end
  end
  return result
end

local function refresh()
  if busy then
    return
  end

  busy = true
  local accepted = noctalia.runAsync({ "zpool", "list", "-H", "-o", "name,health,capacity" }, function(result)
    busy = false
    loaded = true
    if result.timedOut or result.exitCode ~= 0 then
      pools = {}
    else
      pools = parsePools(result.stdout)
    end
    render()
  end)

  if not accepted then
    busy = false
    loaded = true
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
  noctalia.setUpdateInterval(REFRESH_MS)
  render()
  refresh()
end
