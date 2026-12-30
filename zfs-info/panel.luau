--!nonstrict
local REFRESH_MS = 5000

local isOpen = false
local selectedPool = nil
local generation = 0
local summary = nil
local datasets = {}
local scanText = nil
local errorsText = nil
local ioStats = nil
local errorMessage = nil

local function trim(value)
  return noctalia.string.trim(value or "")
end

local function splitTabs(line)
  local fields = {}
  for field in (line .. "\t"):gmatch("(.-)\t") do
    table.insert(fields, field)
  end
  return fields
end

local function healthColor(health)
  if health == "ONLINE" then return "primary" end
  if health == "DEGRADED" then return "secondary" end
  return "error"
end

local function capacityNumber(value)
  local num = tonumber((value or ""):match("([%d%.]+)")) or 0
  return math.max(0, math.min(100, num))
end

local function capacityColor(pct)
  if pct >= 90 then return "error" end
  if pct >= 80 then return "secondary" end
  return "primary"
end

local function isUseful(value)
  return value and value ~= "" and value ~= "-" and value ~= "none" and value ~= "off"
end

local function kv(label, value, valueColor)
  return ui.row({ gap = 16, align = "center", justify = "space_between" }, {
    ui.label({ text = label, color = "on_surface_variant" }),
    ui.label({
      text = tostring(value or "—"),
      color = valueColor or "on_surface",
      fontWeight = "bold",
      textAlign = "right",
    }),
  })
end

local function section(title, children)
  local content = {
    ui.label({ text = title, fontSize = 15, fontWeight = "bold", color = "on_surface" }),
  }
  for _, child in ipairs(children) do
    table.insert(content, child)
  end
  return ui.column({
    gap = 8,
    padding = 12,
    fill = "surface_variant/0.45",
    radius = 10,
  }, content)
end

local function addUseful(rows, label, value)
  if isUseful(value) then
    table.insert(rows, kv(label, value))
  end
end

local function datasetCard(dataset)
  local rows = {
    ui.row({ gap = 8, align = "center", justify = "space_between" }, {
      ui.label({ text = dataset.name, fontWeight = "bold", color = "on_surface", maxLines = 1, flexGrow = 1 }),
      ui.label({ text = dataset.type, color = "outline", fontSize = 11 }),
    }),
    ui.separator({ color = "outline/0.20" }),
    kv(noctalia.tr("label.used"), dataset.used),
    kv(noctalia.tr("label.available"), dataset.available),
    kv(noctalia.tr("label.referenced"), dataset.referenced),
  }

  addUseful(rows, noctalia.tr("label.mountpoint"), dataset.mountpoint)
  addUseful(rows, noctalia.tr("label.compression"), dataset.compression)
  if isUseful(dataset.compressratio) and dataset.compressratio ~= "1.00x" then
    table.insert(rows, kv(noctalia.tr("label.ratio"), dataset.compressratio))
  end
  addUseful(rows, noctalia.tr("label.quota"), dataset.quota)
  addUseful(rows, noctalia.tr("label.refquota"), dataset.refquota)

  return ui.column({
    gap = 6,
    padding = 10,
    fill = "surface/0.40",
    radius = 8,
  }, rows)
end

local function buildBody()
  local body = {}

  if errorMessage then
    table.insert(body, section(noctalia.tr("section.error"), {
      ui.label({ text = errorMessage, color = "error", maxLines = 4 }),
    }))
  end

  if summary then
    local pct = capacityNumber(summary.capacity)
    local overview = {
      kv(noctalia.tr("label.health"), summary.health, healthColor(summary.health)),
      ui.progress({ progress = pct / 100, fill = capacityColor(pct), track = "outline/0.25", height = 8 }),
      kv(noctalia.tr("label.capacity"), summary.capacity, capacityColor(pct)),
      kv(noctalia.tr("label.size"), summary.size),
      kv(noctalia.tr("label.allocated"), summary.allocated),
      kv(noctalia.tr("label.free"), summary.free),
    }
    addUseful(overview, noctalia.tr("label.fragmentation"), summary.fragmentation)
    if isUseful(summary.dedupratio) and summary.dedupratio ~= "1.00x" then
      table.insert(overview, kv(noctalia.tr("label.dedup"), summary.dedupratio))
    end
    table.insert(body, section(noctalia.tr("section.overview"), overview))
  end

  if scanText then
    table.insert(body, section(noctalia.tr("section.scan"), {
      ui.label({ text = scanText, color = "on_surface", maxLines = 5 }),
    }))
  end

  if errorsText then
    local ok = errorsText == "No known data errors"
    table.insert(body, section(noctalia.tr("section.errors"), {
      ui.label({ text = errorsText, color = ok and "on_surface" or "error", maxLines = 6 }),
    }))
  end

  if ioStats then
    table.insert(body, section(noctalia.tr("section.io"), {
      kv(noctalia.tr("label.read_ops"), ioStats.readOps),
      kv(noctalia.tr("label.write_ops"), ioStats.writeOps),
      kv(noctalia.tr("label.read_bw"), ioStats.readBandwidth .. "/s"),
      kv(noctalia.tr("label.write_bw"), ioStats.writeBandwidth .. "/s"),
    }))
  end

  if #datasets == 0 then
    table.insert(body, section(noctalia.tr("section.datasets"), {
      ui.label({ text = noctalia.tr("empty.datasets"), color = "outline" }),
    }))
  else
    local cards = {}
    for _, dataset in ipairs(datasets) do
      table.insert(cards, datasetCard(dataset))
    end
    table.insert(body, section(string.format(noctalia.tr("section.datasets_count"), #datasets), cards))
  end

  return body
end

local function render()
  if not isOpen then
    return
  end

  local health = summary and summary.health or nil
  panel.render(ui.column({ flexGrow = 1, gap = 0, align = "stretch" }, {
    ui.row({ padding = 14, gap = 10, align = "center" }, {
      ui.glyph({ name = "database", size = 22, color = health and healthColor(health) or "on_surface" }),
      ui.column({ gap = 2, flexGrow = 1 }, {
        ui.label({ text = selectedPool or "ZFS", fontSize = 18, fontWeight = "bold" }),
        ui.label({
          text = health or noctalia.tr("panel.loading"),
          color = health and healthColor(health) or "outline",
        }),
      }),
      ui.button({ glyph = "refresh", variant = "ghost", tooltip = noctalia.tr("action.refresh"), onClick = "refreshNow" }),
      ui.button({ glyph = "settings", variant = "ghost", tooltip = noctalia.tr("action.settings"), onClick = "openPluginSettings" }),
      ui.button({ glyph = "close", variant = "ghost", tooltip = noctalia.tr("action.close"), onClick = "closePanel" }),
    }),
    ui.separator({ color = "outline/0.3" }),
    ui.scroll({ flexGrow = 1, gap = 12, padding = 14, align = "stretch" }, buildBody()),
  }))
end

local function resetPoolData()
  summary = nil
  datasets = {}
  scanText = nil
  errorsText = nil
  ioStats = nil
  errorMessage = nil
end

local function isCurrent(token, pool)
  return isOpen and token == generation and pool == selectedPool
end

local function refresh()
  if not isOpen or not selectedPool or selectedPool == "" then
    return
  end

  generation = generation + 1
  local token = generation
  local pool = selectedPool
  errorMessage = nil

  noctalia.runAsync({
    "zpool", "list", "-H", "-o",
    "name,size,allocated,free,fragmentation,capacity,dedupratio,health",
    pool,
  }, function(result)
    if not isCurrent(token, pool) then
      return
    end
    if result.timedOut or result.exitCode ~= 0 then
      local err = trim(result.stderr)
      errorMessage = err ~= "" and err or noctalia.tr("error.read_pool")
      render()
      return
    end
    local f = splitTabs(trim(result.stdout))
    if #f >= 8 then
      summary = {
        name = f[1], size = f[2], allocated = f[3], free = f[4],
        fragmentation = f[5], capacity = f[6], dedupratio = f[7], health = f[8],
      }
    end
    render()
  end)

  noctalia.runAsync({
    "zfs", "list", "-H", "-r", "-t", "filesystem,volume", "-o",
    "name,type,used,avail,refer,mountpoint,compression,compressratio,quota,refquota",
    pool,
  }, function(result)
    if not isCurrent(token, pool) or result.timedOut or result.exitCode ~= 0 then
      return
    end
    local nextDatasets = {}
    for line in (result.stdout or ""):gmatch("[^\r\n]+") do
      local f = splitTabs(line)
      if #f >= 10 then
        table.insert(nextDatasets, {
          name = f[1], type = f[2], used = f[3], available = f[4], referenced = f[5],
          mountpoint = f[6], compression = f[7], compressratio = f[8], quota = f[9], refquota = f[10],
        })
      end
    end
    datasets = nextDatasets
    render()
  end)

  noctalia.runAsync({ "zpool", "status", pool }, function(result)
    if not isCurrent(token, pool) or result.timedOut or result.exitCode ~= 0 then
      return
    end
    scanText, errorsText = nil, nil
    for line in trim(result.stdout):gmatch("[^\r\n]+") do
      local scan = line:match("^%s*scan:%s*(.+)$")
      if scan then scanText = scan end
      local err = line:match("^%s*errors:%s*(.+)$")
      if err then errorsText = err end
    end
    render()
  end)

  noctalia.runAsync({ "zpool", "iostat", "-H", "-y", pool, "1", "1" }, function(result)
    if not isCurrent(token, pool) or result.timedOut or result.exitCode ~= 0 then
      return
    end
    local f = splitTabs(trim(result.stdout))
    if #f >= 7 then
      ioStats = {
        readOps = f[4], writeOps = f[5], readBandwidth = f[6], writeBandwidth = f[7],
      }
    end
    render()
  end)
end

local function selectDefaultPool()
  local token = generation
  noctalia.runAsync({ "zpool", "list", "-H", "-o", "name" }, function(result)
    if not isOpen or token ~= generation or (selectedPool and selectedPool ~= "") then
      return
    end
    if not result.timedOut and result.exitCode == 0 then
      local first = trim(result.stdout):match("^%S+")
      if first then
        selectedPool = first
        noctalia.state.set("selected_pool", first)
        render()
        refresh()
        return
      end
    end
    errorMessage = noctalia.tr("error.no_pools")
    render()
  end)
end

function onOpen()
  isOpen = true
  selectedPool = noctalia.state.get("selected_pool")
  noctalia.state.set("panel_open", true)
  noctalia.setUpdateInterval(REFRESH_MS)
  render()
  if selectedPool and selectedPool ~= "" then
    refresh()
  else
    selectDefaultPool()
  end
end

function onClose()
  isOpen = false
  generation = generation + 1
  noctalia.state.set("panel_open", false)
end

function update()
  refresh()
end

function refreshNow()
  refresh()
end

function openPluginSettings()
  noctalia.openSettings()
end

function closePanel()
  panel.close()
end

noctalia.state.watch("selected_pool", function(value)
  if type(value) ~= "string" or value == "" or value == selectedPool then
    return
  end
  selectedPool = value
  if isOpen then
    resetPoolData()
    render()
    refresh()
  end
end)
