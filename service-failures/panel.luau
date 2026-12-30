--!nonstrict
local backend = require("./backend.luau")

local REFRESH_MS = 10000

local isOpen = false
local busy = false
local loading = true
local generation = 0
local units = {}
local errors = {}

local function scopeLabel(scope)
  return noctalia.tr("scope." .. scope)
end

local function errorMessage(entry)
  local base = string.format(noctalia.tr("error.check"), scopeLabel(entry.scope))
  if entry.detail ~= "" then
    return base .. ": " .. entry.detail
  end
  return base
end

local function unitCard(unit)
  local rows = {
    ui.row({ gap = 8, align = "center" }, {
      ui.label({ text = unit.name, fontWeight = "bold", color = "error", flexGrow = 1 }),
      ui.label({ text = scopeLabel(unit.scope), color = "outline", fontSize = 12 }),
    }),
  }

  if unit.description ~= "" then
    table.insert(rows, ui.label({ text = unit.description, color = "on_surface_variant", maxLines = 3 }))
  end

  table.insert(rows, ui.label({
    text = unit.details or noctalia.tr("panel.loading_details"),
    color = "on_surface",
    maxLines = 40,
  }))

  return ui.column({
    gap = 8,
    padding = 12,
    radius = 10,
    fill = "surface_variant/0.45",
  }, rows)
end

local function subtitleText()
  if loading then
    return noctalia.tr("panel.checking")
  end
  if #units == 1 then
    return noctalia.tr("panel.subtitle_one")
  end
  return string.format(noctalia.tr("panel.subtitle_many"), #units)
end

local function render()
  if not isOpen then
    return
  end

  local body = {}
  for _, entry in ipairs(errors) do
    table.insert(body, ui.label({ text = errorMessage(entry), color = "secondary", maxLines = 4 }))
  end

  for _, unit in ipairs(units) do
    table.insert(body, unitCard(unit))
  end

  if #units == 0 then
    local text = loading and noctalia.tr("panel.checking")
      or (#errors == 0 and noctalia.tr("panel.healthy") or noctalia.tr("panel.partial"))
    table.insert(body, ui.column({
      padding = 14,
      radius = 10,
      fill = "surface_variant/0.45",
    }, {
      ui.label({ text = text, color = "on_surface_variant", maxLines = 4 }),
    }))
  end

  panel.render(ui.column({ flexGrow = 1, gap = 0, align = "stretch" }, {
    ui.row({ padding = 14, gap = 10, align = "center" }, {
      ui.glyph({ name = "activity", size = 22, color = #units > 0 and "error" or "outline" }),
      ui.column({ gap = 2, flexGrow = 1 }, {
        ui.label({ text = noctalia.tr("panel.title"), fontSize = 18, fontWeight = "bold" }),
        ui.label({ text = subtitleText(), color = "on_surface_variant" }),
      }),
      ui.button({ glyph = "refresh", variant = "ghost", tooltip = noctalia.tr("action.refresh"), onClick = "refreshNow" }),
      ui.button({ glyph = "close", variant = "ghost", tooltip = noctalia.tr("action.close"), onClick = "closePanel" }),
    }),
    ui.separator({ color = "outline/0.3" }),
    ui.scroll({ flexGrow = 1, gap = 12, padding = 14, align = "stretch" }, body),
  }))
end

local function refresh()
  if not isOpen or busy then
    return
  end

  busy = true
  generation = generation + 1
  local token = generation

  local cached = {}
  for _, unit in ipairs(units) do
    cached[unit.scope .. ":" .. unit.name] = unit.details
  end

  local function isCurrent()
    return isOpen and generation == token
  end

  backend.list(function(result)
    if not isCurrent() then
      return
    end

    units = result.units
    errors = result.errors
    loading = false

    for _, unit in ipairs(units) do
      unit.details = cached[unit.scope .. ":" .. unit.name]
    end
    render()

    local remaining = #units
    if remaining == 0 then
      busy = false
      return
    end

    for _, unit in ipairs(units) do
      backend.status(unit, function(output, err)
        if not isCurrent() then
          return
        end

        if output then
          unit.details = output
        else
          unit.details = noctalia.tr("error.details") .. (err ~= "" and (" " .. err) or "")
        end

        remaining = remaining - 1
        if remaining == 0 then
          busy = false
        end
        render()
      end)
    end
  end)
end

function onOpen()
  isOpen = true
  loading = true
  units = {}
  errors = {}
  noctalia.setUpdateInterval(REFRESH_MS)
  render()
  refresh()
end

function onClose()
  isOpen = false
  busy = false
  generation = generation + 1
end

function update()
  refresh()
end

function refreshNow()
  busy = false
  refresh()
end

function closePanel()
  panel.close()
end
