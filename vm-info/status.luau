--!nonstrict
local backend = require("./backend.luau")

local PANEL_ID = "nortica/vm-info:details"
local REFRESH_MS = 15000

local busy = false
local snapshot = nil

local function glyphColor()
  if not snapshot then
    return "outline"
  end
  if snapshot.available == 0 or snapshot.crashed > 0 then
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
  if not snapshot then
    return noctalia.tr("tooltip.checking")
  end
  if snapshot.available == 0 then
    return noctalia.tr("tooltip.unavailable")
  end

  local lines = {
    string.format(noctalia.tr("tooltip.summary"), snapshot.running, snapshot.total),
  }
  for _, connection in ipairs(backend.CONNECTIONS) do
    local count = snapshot.perConnection[connection.label]
    if count ~= nil then
      table.insert(lines, string.format("%s: %d", noctalia.tr("connection." .. connection.label), count))
    end
  end
  return table.concat(lines, "\n")
end

local function render()
  barWidget.setGlyph("server")
  barWidget.setGlyphColor(glyphColor())
  barWidget.setText("")
  barWidget.setTooltip(tooltipText())
end

local function rebuild(results)
  local next = {
    available = 0,
    total = 0,
    running = 0,
    paused = 0,
    crashed = 0,
    perConnection = {},
  }

  for index, connection in ipairs(backend.CONNECTIONS) do
    local result = results[index]
    if result and result.exitCode == 0 and not result.timedOut then
      next.available = next.available + 1
      local domains = backend.parseDomstats(result.stdout, connection)
      next.perConnection[connection.label] = #domains
      next.total = next.total + #domains

      for _, domain in ipairs(domains) do
        local state = tonumber(domain.stats["state.state"]) or 0
        if backend.isRunning(state) then
          next.running = next.running + 1
        elseif state == backend.STATE_PAUSED then
          next.paused = next.paused + 1
        elseif state == backend.STATE_CRASHED then
          next.crashed = next.crashed + 1
        end
      end
    end
  end

  snapshot = next
  render()
end

function onClick()
  noctalia.togglePanel(PANEL_ID)
end

function update()
  noctalia.setUpdateInterval(REFRESH_MS)
  render()
  if busy then
    return
  end

  busy = true
  backend.queryDomstats({ "--state" }, function(results)
    busy = false
    rebuild(results)
  end)
end
