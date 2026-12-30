--!nonstrict
local backend = require("./backend.luau")

local PANEL_ID = "nortica/service-failures:details"
local REFRESH_MS = 10000

local busy = false
local snapshot = nil

local function render()
  local count = snapshot and #snapshot.units or 0
  local failedChecks = snapshot and #snapshot.errors or 0

  barWidget.setGlyph("activity")
  barWidget.setGlyphColor(count > 0 and "error" or (failedChecks > 0 and "secondary" or "outline"))
  barWidget.setText("")

  local tooltip = "Checking systemd services…"
  if snapshot then
    if count == 0 then
      tooltip = "All systemd services healthy"
    elseif count == 1 then
      tooltip = "1 failed systemd service"
    else
      tooltip = string.format("%d failed systemd services", count)
    end
    if failedChecks > 0 then
      tooltip = tooltip .. "\nSome service states could not be checked."
    end
  end

  barWidget.setTooltip(tooltip)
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
  backend.list(function(result)
    snapshot = result
    busy = false
    render()
  end)
end
