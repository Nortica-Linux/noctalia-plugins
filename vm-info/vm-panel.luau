--!nonstrict

local REFRESH_INTERVAL_MS = 5000

local CONNECTIONS = {
    { uri = "qemu:///system", label = "system" },
    { uri = "qemu:///session", label = "session" },
}

local STATE_NAMES = {
    [0] = "No state",
    [1] = "Running",
    [2] = "Blocked",
    [3] = "Paused",
    [4] = "Shutting down",
    [5] = "Shut off",
    [6] = "Crashed",
    [7] = "Suspended",
}

local isOpen = false
local busy = false
local generation = 0

local vms = {}
local availableConnections = {}
local metadataCache = {}
local ipCache = {}

local function trim(value)
    return noctalia.string.trim(value or "")
end

local function unquote(value)
    local text = trim(value)
    return text:match("^'(.*)'$") or text:match('^"(.*)"$') or text
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function formatBytes(value)
    local number = tonumber(value)
    if number == nil then
        return "—"
    end

    local units = { "B", "KiB", "MiB", "GiB", "TiB", "PiB" }
    local unit = 1

    while number >= 1024 and unit < #units do
        number /= 1024
        unit += 1
    end

    if unit == 1 or number >= 100 then
        return string.format("%.0f %s", number, units[unit])
    elseif number >= 10 then
        return string.format("%.1f %s", number, units[unit])
    end

    return string.format("%.2f %s", number, units[unit])
end

local function formatKiB(value)
    local number = tonumber(value)
    return number ~= nil and formatBytes(number * 1024) or "—"
end

local function stateName(state)
    return STATE_NAMES[state] or ("Unknown (" .. tostring(state) .. ")")
end

local function stateColor(state)
    if state == 1 or state == 2 then
        return "primary"
    elseif state == 3 or state == 4 or state == 7 then
        return "secondary"
    elseif state == 6 then
        return "error"
    end
    return "outline"
end

local function isRunningState(state)
    return state == 1 or state == 2 or state == 3
end

local function vmKey(uri, name)
    return uri .. "\n" .. name
end

local function parseDomstats(stdout, connection)
    local domains = {}
    local current = nil

    for line in (stdout or ""):gmatch("[^\r\n]+") do
        local text = trim(line)
        local name = text:match("^Domain:%s*'(.+)'$")

        if name ~= nil then
            current = {
                name = name,
                uri = connection.uri,
                connection = connection.label,
                stats = {},
            }
            table.insert(domains, current)
        elseif current ~= nil then
            local key, value = text:match("^([^=]+)=(.*)$")
            if key ~= nil then
                current.stats[trim(key)] = unquote(value)
            end
        end
    end

    return domains
end

local function buildDisks(stats)
    local disks = {}
    local count = tonumber(stats["block.count"]) or 0

    for index = 0, count - 1 do
        local prefix = "block." .. tostring(index) .. "."
        local name = stats[prefix .. "name"]
        local path = stats[prefix .. "path"]
        local capacity = tonumber(stats[prefix .. "capacity"])

        if name ~= nil or path ~= nil then
            table.insert(disks, {
                name = name or "disk",
                path = path,
                capacity = capacity,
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
    vm.memoryMaximumKiB = tonumber(stats["balloon.maximum"])
    vm.memoryUnusedKiB = tonumber(stats["balloon.unused"])

    if vm.memoryCurrentKiB ~= nil and vm.memoryUnusedKiB ~= nil then
        vm.memoryUsedKiB = math.max(0, vm.memoryCurrentKiB - vm.memoryUnusedKiB)
        if vm.memoryCurrentKiB > 0 then
            vm.memoryPercent = clamp(
                vm.memoryUsedKiB / vm.memoryCurrentKiB * 100,
                0,
                100
            )
        end
    end

    vm.disks = buildDisks(stats)
    vm.metadata = metadataCache[key]
    vm.ips = ipCache[key] or {}
end

local function parseDominfo(stdout)
    local info = {}

    for line in (stdout or ""):gmatch("[^\r\n]+") do
        local key, value = line:match("^%s*([^:]+):%s*(.-)%s*$")
        if key ~= nil then
            info[trim(key)] = trim(value)
        end
    end

    return {
        uuid = info["UUID"],
        vcpus = tonumber(info["CPU(s)"]),
        maxMemory = info["Max memory"],
        usedMemory = info["Used memory"],
    }
end

local function isRelevantIPv4(address)
    local ip = address:match("^([^/]+)") or address

    if ip == "0.0.0.0" or ip == "255.255.255.255" then
        return false
    end

    local first = tonumber(ip:match("^(%d+)%.") or "")
    if first == 127 then
        return false
    end

    return ip:match("^%d+%.%d+%.%d+%.%d+$") ~= nil
end

local function parseIpAddresses(stdout)
    local addresses = {}
    local seen = {}

    for line in (stdout or ""):gmatch("[^\r\n]+") do
        local family, address = line:match("^%s*%S+%s+%S+%s+(ipv[46])%s+(%S+)%s*$")

        if family == "ipv4" and address ~= nil then
            local ip = address:match("^([^/]+)") or address

            if isRelevantIPv4(ip) and not seen[ip] then
                seen[ip] = true
                table.insert(addresses, ip)
            end
        end
    end

    table.sort(addresses)
    return addresses
end

local function connectionSummary()
    local labels = {}

    for _, connection in ipairs(CONNECTIONS) do
        if availableConnections[connection.label] then
            table.insert(labels, connection.label)
        end
    end

    return table.concat(labels, " + ")
end

local function kv(label, value, valueColor)
    return ui.row({
        gap = 16,
        align = "center",
        justify = "space_between",
    }, {
        ui.label({
            text = label,
            color = "on_surface_variant",
        }),
        ui.label({
            text = tostring(value or "—"),
            color = valueColor or "on_surface",
            fontWeight = "bold",
            textAlign = "right",
            maxLines = 3,
        }),
    })
end

local function memoryMeter(vm)
    local text

    if vm.memoryUsedKiB ~= nil and vm.memoryCurrentKiB ~= nil then
        text = formatKiB(vm.memoryUsedKiB) .. " / " .. formatKiB(vm.memoryCurrentKiB)
    elseif vm.memoryCurrentKiB ~= nil then
        text = formatKiB(vm.memoryCurrentKiB)
    elseif vm.metadata ~= nil and vm.metadata.usedMemory ~= nil then
        text = vm.metadata.usedMemory
    else
        text = "—"
    end

    if vm.memoryPercent == nil then
        return kv("Memory", text)
    end

    local color = vm.memoryPercent >= 90 and "error" or "primary"

    return ui.column({ gap = 5 }, {
        ui.row({
            gap = 10,
            align = "center",
            justify = "space_between",
        }, {
            ui.label({ text = "Memory", color = "on_surface_variant" }),
            ui.label({
                text = text,
                color = color,
                fontWeight = "bold",
            }),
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
    if disks == nil or #disks == 0 then
        return "—"
    end

    local lines = {}

    for _, disk in ipairs(disks) do
        local text = disk.name

        if disk.capacity ~= nil then
            text = text .. " · " .. formatBytes(disk.capacity)
        end

        if disk.path ~= nil and disk.path ~= "" then
            text = text .. "\n" .. disk.path
        end

        table.insert(lines, text)
    end

    return table.concat(lines, "\n")
end

local function ipText(ips)
    if ips == nil or #ips == 0 then
        return "—"
    end

    return table.concat(ips, "\n")
end

local function vmCard(vm)
    local metadata = vm.metadata or {}
    local vcpus = vm.vcpus or metadata.vcpus

    local card = {
        ui.row({
            gap = 10,
            align = "center",
        }, {
            ui.glyph({
                name = "server",
                size = 20,
                color = stateColor(vm.state),
            }),
            ui.column({
                gap = 1,
                flexGrow = 1,
            }, {
                ui.label({
                    text = vm.name,
                    fontSize = 16,
                    fontWeight = "bold",
                    color = "on_surface",
                }),
                ui.label({
                    text = vm.connection .. " · " .. stateName(vm.state),
                    color = stateColor(vm.state),
                    fontSize = 12,
                }),
            }),
            ui.label({
                text = vcpus ~= nil and (tostring(vcpus) .. " vCPU") or "",
                color = "outline",
                fontSize = 12,
            }),
        }),
        ui.separator({ color = "outline/0.20" }),
    }

    table.insert(card, memoryMeter(vm))

    if isRunningState(vm.state) then
        table.insert(card, kv("IPv4", ipText(vm.ips)))
    else
        table.insert(card, kv("IPv4", "—"))
    end

    table.insert(card, kv("Disks", diskText(vm.disks)))

    if metadata.uuid ~= nil then
        table.insert(card, kv("UUID", metadata.uuid))
    end

    return ui.column({
        gap = 8,
        padding = 12,
        fill = "surface_variant/0.45",
        radius = 10,
    }, card)
end

local function buildBody()
    local body = {}

    if #vms == 0 then
        local noConnection = next(availableConnections) == nil

        table.insert(body, ui.column({
            gap = 8,
            padding = 14,
            fill = "surface_variant/0.45",
            radius = 10,
        }, {
            ui.label({
                text = noConnection
                    and "Could not connect to qemu:///system or qemu:///session."
                    or "No QEMU/KVM virtual machines found.",
                color = noConnection and "error" or "on_surface",
                fontWeight = "bold",
            }),
            ui.label({
                text = noConnection
                    and "Check that libvirt is running and that your user can access its socket."
                    or "The panel checks both system and session libvirt connections automatically.",
                color = "on_surface_variant",
                maxLines = 4,
            }),
        }))

        return body
    end

    for _, vm in ipairs(vms) do
        table.insert(body, vmCard(vm))
    end

    return body
end

local function counts()
    local running = 0
    local paused = 0

    for _, vm in ipairs(vms) do
        if vm.state == 1 or vm.state == 2 then
            running += 1
        elseif vm.state == 3 then
            paused += 1
        end
    end

    return running, paused
end

local function render()
    if not isOpen then
        return
    end

    local running, paused = counts()
    local subtitle = string.format("%d running / %d total", running, #vms)

    if paused > 0 then
        subtitle = subtitle .. string.format(" · %d paused", paused)
    end

    local connections = connectionSummary()
    if connections ~= "" then
        subtitle = subtitle .. " · " .. connections
    end

    panel.render(ui.column({
        flexGrow = 1,
        gap = 0,
        align = "stretch",
    }, {
        ui.row({
            padding = 14,
            gap = 10,
            align = "center",
        }, {
            ui.glyph({
                name = "server",
                size = 22,
                color = running > 0 and "primary" or "on_surface",
            }),
            ui.column({
                gap = 1,
                flexGrow = 1,
            }, {
                ui.label({
                    text = "Virtual Machines",
                    fontSize = 18,
                    fontWeight = "bold",
                }),
                ui.label({
                    text = busy and (subtitle .. " · refreshing…") or subtitle,
                    color = "outline",
                }),
            }),
            ui.button({
                glyph = "refresh",
                variant = "ghost",
                tooltip = "Refresh",
                onClick = "refreshNow",
            }),
            ui.button({
                glyph = "close",
                variant = "ghost",
                tooltip = "Close",
                onClick = "closePanel",
            }),
        }),
        ui.separator({ color = "outline/0.3" }),
        ui.scroll({
            flexGrow = 1,
            gap = 12,
            padding = 14,
            align = "stretch",
        }, buildBody()),
    }))
end

local function findCurrentVm(key)
    for _, vm in ipairs(vms) do
        if vmKey(vm.uri, vm.name) == key then
            return vm
        end
    end
    return nil
end

local function queryMetadata(vm, token)
    local key = vmKey(vm.uri, vm.name)

    if metadataCache[key] ~= nil then
        vm.metadata = metadataCache[key]
        return
    end

    noctalia.runAsync({
        "virsh", "-c", vm.uri, "dominfo", vm.name,
    }, function(result)
        if not isOpen or token ~= generation then
            return
        end

        if result.exitCode == 0 and not result.timedOut then
            metadataCache[key] = parseDominfo(result.stdout)

            local current = findCurrentVm(key)
            if current ~= nil then
                current.metadata = metadataCache[key]
                if current.vcpus == nil then
                    current.vcpus = current.metadata.vcpus
                end
            end

            render()
        end
    end)
end

local function queryIpSource(vm, token, sourceIndex)
    local sources = { "agent", "lease", "arp" }
    local source = sources[sourceIndex]

    if source == nil then
        return
    end

    local key = vmKey(vm.uri, vm.name)

    noctalia.runAsync({
        "virsh", "-c", vm.uri,
        "domifaddr", vm.name,
        "--full", "--source", source,
    }, function(result)
        if not isOpen or token ~= generation then
            return
        end

        local addresses = {}
        if result.exitCode == 0 and not result.timedOut then
            addresses = parseIpAddresses(result.stdout)
        end

        if #addresses == 0 and sourceIndex < #sources then
            queryIpSource(vm, token, sourceIndex + 1)
            return
        end

        ipCache[key] = addresses

        local current = findCurrentVm(key)
        if current ~= nil then
            current.ips = addresses
        end

        render()
    end)
end

local function finishRefresh(results, token)
    if not isOpen or token ~= generation then
        return
    end

    local nextVms = {}
    local nextAvailable = {}

    for index, connection in ipairs(CONNECTIONS) do
        local result = results[index]

        if result ~= nil and result.exitCode == 0 and not result.timedOut then
            nextAvailable[connection.label] = true

            for _, vm in ipairs(parseDomstats(result.stdout, connection)) do
                applyStats(vm)
                table.insert(nextVms, vm)
            end
        end
    end

    table.sort(nextVms, function(a, b)
        local function rank(state)
            if state == 1 or state == 2 then return 1 end
            if state == 3 then return 2 end
            if state == 4 or state == 7 then return 3 end
            if state == 6 then return 4 end
            return 5
        end

        local ar = rank(a.state)
        local br = rank(b.state)

        if ar ~= br then
            return ar < br
        end

        if a.name ~= b.name then
            return a.name:lower() < b.name:lower()
        end

        return a.connection < b.connection
    end)

    vms = nextVms
    availableConnections = nextAvailable
    busy = false
    render()

    for _, vm in ipairs(vms) do
        queryMetadata(vm, token)

        if isRunningState(vm.state) then
            queryIpSource(vm, token, 1)
        end
    end
end

local function refresh()
    if not isOpen or busy then
        return
    end

    busy = true
    generation += 1
    local token = generation

    local results = {}
    local pending = #CONNECTIONS

    render()

    local function completed()
        pending -= 1
        if pending == 0 then
            finishRefresh(results, token)
        end
    end

    for index, connection in ipairs(CONNECTIONS) do
        local accepted = noctalia.runAsync({
            "virsh", "-c", connection.uri,
            "domstats", "--raw",
            "--state", "--balloon", "--vcpu", "--block",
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

function onOpen(context)
    isOpen = true
    busy = false
    generation += 1
    metadataCache = {}
    ipCache = {}

    noctalia.setUpdateInterval(REFRESH_INTERVAL_MS)
    render()
    refresh()
end

function onClose()
    isOpen = false
    busy = false
    generation += 1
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
