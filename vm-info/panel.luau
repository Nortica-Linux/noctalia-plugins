--!nonstrict
local backend = require("./backend.luau")

local REFRESH_MS = 5000
local IP_SOURCES = { "agent", "lease", "arp" }
local BYTE_UNITS = { "B", "KiB", "MiB", "GiB", "TiB", "PiB" }

local isOpen = false
local busy = false
local loading = true
local generation = 0
local vms = {}
local available = {}
local metadataCache = {}
local ipCache = {}

local function clamp(value, lo, hi)
  return math.max(lo, math.min(hi, value))
end

local function vmKey(uri, name)
  return uri .. "\n" .. name
end

local function formatBytes(value)
  local num = tonumber(value)
  if not num then
    return "—"
  end
  local unit = 1
  while num >= 1024 and unit < #BYTE_UNITS do
    num = num / 1024
    unit = unit + 1
  end
  if unit == 1 or num >= 100 then
    return string.format("%.0f %s", num, BYTE_UNITS[unit])
  elseif num >= 10 then
    return string.format("%.1f %s", num, BYTE_UNITS[unit])
  end
  return string.format("%.2f %s", num, BYTE_UNITS[unit])
end

local function formatKiB(value)
  local num = tonumber(value)
  return num and formatBytes(num * 1024) or "—"
end

local function buildDisks(stats)
  local disks = {}
  local count = tonumber(stats["block.count"]) or 0
  for i = 0, count - 1 do
    local prefix = "block." .. tostring(i) .. "."
    local name = stats[prefix .. "name"]
    local path = stats[prefix .. "path"]
    if name or path then
      table.insert(disks, {
        name = name or "disk",
        path = path,
        capacity = tonumber(stats[prefix .. "capacity"]),
      })
    end
  end
  return disks
end

local function applyStats(vm)
  local stats = vm.stats
  local key = vmKey(vm.uri, vm.name)

  vm.state = tonumber(stats["state.state"]) or 0
  vm.vcpus = tonumber(stats["vcpu.current"] or stats["vcpu.maximum"])
  vm.memoryCurrentKiB = tonumber(stats["balloon.current"])
  vm.memoryUnusedKiB = tonumber(stats["balloon.unused"])

  if vm.memoryCurrentKiB and vm.memoryUnusedKiB then
    vm.memoryUsedKiB = math.max(0, vm.memoryCurrentKiB - vm.memoryUnusedKiB)
    if vm.memoryCurrentKiB > 0 then
      vm.memoryPercent = clamp(vm.memoryUsedKiB / vm.memoryCurrentKiB * 100, 0, 100)
    end
  end

  vm.disks = buildDisks(stats)
  vm.metadata = metadataCache[key]
  vm.ips = ipCache[key] or {}
end

local function kv(label, value, valueColor)
  return ui.row({ gap = 16, align = "center", justify = "space_between" }, {
    ui.label({ text = label, color = "on_surface_variant" }),
    ui.label({
      text = tostring(value or "—"),
      color = valueColor or "on_surface",
      fontWeight = "bold",
      textAlign = "right",
      maxLines = 4,
    }),
  })
end

local function memoryRow(vm)
  local text = "—"
  if vm.memoryUsedKiB and vm.memoryCurrentKiB then
    text = formatKiB(vm.memoryUsedKiB) .. " / " .. formatKiB(vm.memoryCurrentKiB)
  elseif vm.memoryCurrentKiB then
    text = formatKiB(vm.memoryCurrentKiB)
  elseif vm.metadata and vm.metadata.usedMemory then
    text = vm.metadata.usedMemory
  end

  if not vm.memoryPercent then
    return kv(noctalia.tr("label.memory"), text)
  end

  local color = vm.memoryPercent >= 90 and "error" or "primary"
  return ui.column({ gap = 5 }, {
    ui.row({ gap = 10, align = "center", justify = "space_between" }, {
      ui.label({ text = noctalia.tr("label.memory"), color = "on_surface_variant" }),
      ui.label({ text = text, color = color, fontWeight = "bold" }),
    }),
    ui.progress({
      progress = clamp(vm.memoryPercent / 100, 0, 1),
      fill = color,
      track = "outline/0.25",
      height = 7,
    }),
  })
end

local function diskText(disks)
  local lines = {}
  for _, disk in ipairs(disks) do
    local line = disk.name
    if disk.capacity then
      line = line .. " · " .. formatBytes(disk.capacity)
    end
    if disk.path and disk.path ~= "" then
      line = line .. "\n" .. disk.path
    end
    table.insert(lines, line)
  end
  return table.concat(lines, "\n")
end

local function vmCard(vm)
  local meta = vm.metadata or {}
  local vcpus = vm.vcpus or meta.vcpus
  local color = backend.stateColor(vm.state)

  local rows = {
    ui.row({ gap = 10, align = "center" }, {
      ui.glyph({ name = "server", size = 20, color = color }),
      ui.column({ gap = 1, flexGrow = 1 }, {
        ui.label({ text = vm.name, fontSize = 16, fontWeight = "bold", color = "on_surface" }),
        ui.label({
          text = noctalia.tr("connection." .. vm.connection) .. " · " .. backend.stateName(vm.state),
          color = color,
          fontSize = 12,
        }),
      }),
      ui.label({
        text = vcpus and (tostring(vcpus) .. " vCPU") or "",
        color = "outline",
        fontSize = 12,
      }),
    }),
    ui.separator({ color = "outline/0.20" }),
    memoryRow(vm),
  }

  if backend.isActive(vm.state) then
    table.insert(rows, kv(noctalia.tr("label.ipv4"), #vm.ips > 0 and table.concat(vm.ips, "\n") or "—"))
  end

  if #vm.disks > 0 then
    table.insert(rows, kv(noctalia.tr("label.disks"), diskText(vm.disks)))
  end

  if meta.uuid then
    table.insert(rows, kv("UUID", meta.uuid))
  end

  return ui.column({
    gap = 8,
    padding = 12,
    fill = "surface_variant/0.45",
    radius = 10,
  }, rows)
end

local function buildBody()
  if loading and #vms == 0 then
    return {
      ui.column({ padding = 14, fill = "surface_variant/0.45", radius = 10 }, {
        ui.label({ text = noctalia.tr("panel.loading"), color = "on_surface_variant" }),
      }),
    }
  end

  if #vms == 0 then
    local noConn = next(available) == nil
    return {
      ui.column({ gap = 6, padding = 14, fill = "surface_variant/0.45", radius = 10 }, {
        ui.label({
          text = noConn and noctalia.tr("empty.no_connection") or noctalia.tr("empty.no_vms"),
          color = noConn and "error" or "on_surface",
          fontWeight = "bold",
        }),
        ui.label({
          text = noConn and noctalia.tr("empty.no_connection_hint") or noctalia.tr("empty.no_vms_hint"),
          color = "on_surface_variant",
          maxLines = 4,
        }),
      }),
    }
  end

  local body = {}
  for _, vm in ipairs(vms) do
    table.insert(body, vmCard(vm))
  end
  return body
end

local function render()
  if not isOpen then
    return
  end

  local running, paused = 0, 0
  for _, vm in ipairs(vms) do
    if backend.isRunning(vm.state) then
      running = running + 1
    elseif vm.state == backend.STATE_PAUSED then
      paused = paused + 1
    end
  end

  local parts = { string.format(noctalia.tr("panel.subtitle"), running, #vms) }
  if paused > 0 then
    table.insert(parts, string.format(noctalia.tr("panel.paused"), paused))
  end

  local conns = {}
  for _, connection in ipairs(backend.CONNECTIONS) do
    if available[connection.label] then
      table.insert(conns, noctalia.tr("connection." .. connection.label))
    end
  end
  if #conns > 0 then
    table.insert(parts, table.concat(conns, " + "))
  end

  panel.render(ui.column({ flexGrow = 1, gap = 0, align = "stretch" }, {
    ui.row({ padding = 14, gap = 10, align = "center" }, {
      ui.glyph({ name = "server", size = 22, color = running > 0 and "primary" or "on_surface" }),
      ui.column({ gap = 2, flexGrow = 1 }, {
        ui.label({ text = noctalia.tr("panel.title"), fontSize = 18, fontWeight = "bold" }),
        ui.label({ text = table.concat(parts, " · "), color = "on_surface_variant" }),
      }),
      ui.button({ glyph = "refresh", variant = "ghost", tooltip = noctalia.tr("action.refresh"), onClick = "refreshNow" }),
      ui.button({ glyph = "close", variant = "ghost", tooltip = noctalia.tr("action.close"), onClick = "closePanel" }),
    }),
    ui.separator({ color = "outline/0.3" }),
    ui.scroll({ flexGrow = 1, gap = 12, padding = 14, align = "stretch" }, buildBody()),
  }))
end

local function findVm(key)
  for _, vm in ipairs(vms) do
    if vmKey(vm.uri, vm.name) == key then
      return vm
    end
  end
  return nil
end

local function queryMetadata(vm, token)
  local key = vmKey(vm.uri, vm.name)
  if metadataCache[key] then
    return
  end

  noctalia.runAsync({ "virsh", "-c", vm.uri, "dominfo", vm.name }, function(result)
    if not isOpen or token ~= generation then
      return
    end
    if result.exitCode == 0 and not result.timedOut then
      metadataCache[key] = backend.parseDominfo(result.stdout)
      local current = findVm(key)
      if current then
        current.metadata = metadataCache[key]
        current.vcpus = current.vcpus or current.metadata.vcpus
      end
      render()
    end
  end)
end

local function queryIp(vm, token, index)
  local source = IP_SOURCES[index]
  if not source then
    return
  end

  local key = vmKey(vm.uri, vm.name)
  noctalia.runAsync({
    "virsh", "-c", vm.uri, "domifaddr", vm.name, "--full", "--source", source,
  }, function(result)
    if not isOpen or token ~= generation then
      return
    end

    local ips = (result.exitCode == 0 and not result.timedOut) and backend.parseIps(result.stdout) or {}
    if #ips == 0 and index < #IP_SOURCES then
      queryIp(vm, token, index + 1)
      return
    end

    ipCache[key] = ips
    local current = findVm(key)
    if current then
      current.ips = ips
    end
    render()
  end)
end

local function refresh()
  if not isOpen or busy then
    return
  end

  busy = true
  generation = generation + 1
  local token = generation

  backend.queryDomstats({ "--state", "--balloon", "--vcpu", "--block" }, function(results)
    if not isOpen or token ~= generation then
      return
    end

    local nextVms, nextAvailable = {}, {}
    for index, connection in ipairs(backend.CONNECTIONS) do
      local result = results[index]
      if result and result.exitCode == 0 and not result.timedOut then
        nextAvailable[connection.label] = true
        for _, vm in ipairs(backend.parseDomstats(result.stdout, connection)) do
          applyStats(vm)
          table.insert(nextVms, vm)
        end
      end
    end

    table.sort(nextVms, function(a, b)
      local ar, br = backend.stateRank(a.state), backend.stateRank(b.state)
      if ar ~= br then return ar < br end
      if a.name:lower() ~= b.name:lower() then return a.name:lower() < b.name:lower() end
      return a.connection < b.connection
    end)

    vms = nextVms
    available = nextAvailable
    loading = false
    busy = false
    render()

    for _, vm in ipairs(vms) do
      queryMetadata(vm, token)
      if backend.isActive(vm.state) then
        queryIp(vm, token, 1)
      end
    end
  end)
end

function onOpen()
  isOpen = true
  busy = false
  loading = true
  generation = generation + 1
  metadataCache = {}
  ipCache = {}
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
  metadataCache = {}
  refresh()
end

function closePanel()
  panel.close()
end
