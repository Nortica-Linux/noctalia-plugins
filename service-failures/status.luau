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

  local tooltip = noctalia.tr("tooltip.checking")
  if snapshot then
    if count == 0 then
      tooltip = noctalia.tr("tooltip.healthy")
    elseif count == 1 then
      tooltip = noctalia.tr("tooltip.one")
    else
      tooltip = string.format(noctalia.tr("tooltip.many"), count)
    end
    if failedChecks > 0 then
      tooltip = tooltip .. "\n" .. noctalia.tr("tooltip.partial")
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
