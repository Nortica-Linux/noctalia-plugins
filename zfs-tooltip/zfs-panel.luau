--!nonstrict

local REFRESH_INTERVAL_MS = 5000

local isOpen = false
local selectedPool = nil
local generation = 0

local summary = nil
local datasets = {}
local scanText = nil
local errorsText = nil
local io = nil
local errorMessage = nil

local function splitTabs(line)
    local fields = {}

    for field in (line .. "\t"):gmatch("(.-)\t") do
        table.insert(fields, field)
    end

    return fields
end

local function trim(value)
    return noctalia.string.trim(value or "")
end

local function healthColor(health)
    if health == "ONLINE" then
        return "primary"
    end

    if health == "DEGRADED" then
        return "secondary"
    end

    return "error"
end

local function capacityNumber(value)
    local number = tonumber((value or ""):match("([%d%.]+)")) or 0
    return math.max(0, math.min(100, number))
end

local function capacityColor(capacity)
    if capacity >= 90 then
        return "error"
    end

    if capacity >= 80 then
        return "secondary"
    end

    return "primary"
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
            text = tostring(value or "-"),
            color = valueColor or "on_surface",
            fontWeight = "bold",
            textAlign = "right",
        }),
    })
end

local function section(title, children)
    local content = {
        ui.label({
            text = title,
            fontSize = 15,
            fontWeight = "bold",
            color = "on_surface",
        }),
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

local function addIfUseful(children, label, value)
    if value ~= nil and value ~= "" and value ~= "-" and value ~= "none" then
        table.insert(children, kv(label, value))
    end
end

local function datasetCard(dataset)
    local rows = {
        ui.row({
            gap = 8,
            align = "center",
            justify = "space_between",
        }, {
            ui.label({
                text = dataset.name,
                fontWeight = "bold",
                color = "on_surface",
                maxLines = 1,
                flexGrow = 1,
            }),
            ui.label({
                text = dataset.type,
                color = "outline",
                fontSize = 11,
            }),
        }),
        ui.separator({
            color = "outline/0.20",
        }),
        kv("Used", dataset.used),
        kv("Available", dataset.available),
        kv("Referenced", dataset.referenced),
    }

    addIfUseful(rows, "Mountpoint", dataset.mountpoint)
    addIfUseful(rows, "Compression", dataset.compression)
    addIfUseful(rows, "Compression ratio", dataset.compressratio)
    addIfUseful(rows, "Quota", dataset.quota)
    addIfUseful(rows, "Refquota", dataset.refquota)

    return ui.column({
        gap = 6,
        padding = 10,
        fill = "surface/0.40",
        radius = 8,
    }, rows)
end

local function buildBody()
    local body = {}

    if errorMessage ~= nil then
        table.insert(body, section("Error", {
            ui.label({
                text = errorMessage,
                color = "error",
                maxLines = 4,
            }),
        }))
    end

    if summary ~= nil then
        local capacity = capacityNumber(summary.capacity)

        table.insert(body, section("Overview", {
            kv("Health", summary.health, healthColor(summary.health)),
            ui.progress({
                progress = capacity / 100,
                fill = capacityColor(capacity),
                track = "outline/0.25",
                height = 8,
            }),
            kv("Capacity", summary.capacity, capacityColor(capacity)),
            kv("Size", summary.size),
            kv("Allocated", summary.allocated),
            kv("Free", summary.free),
            kv("Fragmentation", summary.fragmentation),
            kv("Dedup ratio", summary.dedupratio),
        }))
    end

    if scanText ~= nil then
        table.insert(body, section("Scan", {
            ui.label({
                text = scanText,
                color = "on_surface",
                maxLines = 5,
            }),
        }))
    end

    if errorsText ~= nil then
        table.insert(body, section("Errors", {
            ui.label({
                text = errorsText,
                color = errorsText == "No known data errors" and "on_surface" or "error",
                maxLines = 6,
            }),
        }))
    end

    if io ~= nil then
        table.insert(body, section("Current I/O", {
            kv("Read ops/s", io.readOps),
            kv("Write ops/s", io.writeOps),
            kv("Read", io.readBandwidth .. "/s"),
            kv("Write", io.writeBandwidth .. "/s"),
        }))
    end

    if #datasets == 0 then
        table.insert(body, section("Datasets", {
            ui.label({
                text = "No datasets found",
                color = "outline",
            }),
        }))
    else
        local nodes = {}

        for _, dataset in ipairs(datasets) do
            table.insert(nodes, datasetCard(dataset))
        end

        table.insert(body, section(
            "Datasets (" .. tostring(#datasets) .. ")",
            nodes
        ))
    end

    return body
end

local function render()
    if not isOpen then
        return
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
                name = "database",
                size = 22,
                color = summary ~= nil and healthColor(summary.health) or "on_surface",
            }),
            ui.column({
                gap = 1,
                flexGrow = 1,
            }, {
                ui.label({
                    text = selectedPool or "ZFS",
                    fontSize = 18,
                    fontWeight = "bold",
                }),
                ui.label({
                    text = summary ~= nil and summary.health or "Loading…",
                    color = summary ~= nil and healthColor(summary.health) or "outline",
                }),
            }),
            ui.button({
                glyph = "settings",
                variant = "ghost",
                tooltip = "ZFS Info settings",
                onClick = "openPluginSettings",
            }),
            ui.button({
                glyph = "close",
                variant = "ghost",
                tooltip = "Close",
                onClick = "closePanel",
            }),
        }),
        ui.separator({
            color = "outline/0.3",
        }),
        ui.scroll({
            flexGrow = 1,
            gap = 12,
            padding = 14,
            align = "stretch",
        }, buildBody()),
    }))
end

local function resetPoolData()
    summary = nil
    datasets = {}
    scanText = nil
    errorsText = nil
    io = nil
    errorMessage = nil
end

local function resultIsCurrent(token, pool)
    return isOpen and token == generation and pool == selectedPool
end

local function parseStatusFacts(text)
    scanText = nil
    errorsText = nil

    for line in text:gmatch("[^\r\n]+") do
        local scan = line:match("^%s*scan:%s*(.+)$")
        if scan ~= nil then
            scanText = scan
        end

        local errors = line:match("^%s*errors:%s*(.+)$")
        if errors ~= nil then
            errorsText = errors
        end
    end
end

local function refreshSummary(pool, token)
    noctalia.runAsync(
        {
            "zpool", "list", "-H", "-o",
            "name,size,allocated,free,fragmentation,capacity,dedupratio,health",
            pool,
        },
        function(result)
            if not resultIsCurrent(token, pool) then
                return
            end

            if result.timedOut or result.exitCode ~= 0 then
                errorMessage = trim(result.stderr)
                if errorMessage == "" then
                    errorMessage = "Unable to read pool information"
                end
                render()
                return
            end

            local fields = splitTabs(trim(result.stdout))

            if #fields >= 8 then
                summary = {
                    name = fields[1],
                    size = fields[2],
                    allocated = fields[3],
                    free = fields[4],
                    fragmentation = fields[5],
                    capacity = fields[6],
                    dedupratio = fields[7],
                    health = fields[8],
                }
            end

            render()
        end
    )
end

local function refreshDatasets(pool, token)
    noctalia.runAsync(
        {
            "zfs", "list", "-H", "-r", "-t", "filesystem,volume", "-o",
            "name,type,used,avail,refer,mountpoint,compression,compressratio,quota,refquota",
            pool,
        },
        function(result)
            if not resultIsCurrent(token, pool) then
                return
            end

            if result.timedOut or result.exitCode ~= 0 then
                return
            end

            local newDatasets = {}

            for line in (result.stdout or ""):gmatch("[^\r\n]+") do
                local fields = splitTabs(line)

                if #fields >= 10 then
                    table.insert(newDatasets, {
                        name = fields[1],
                        type = fields[2],
                        used = fields[3],
                        available = fields[4],
                        referenced = fields[5],
                        mountpoint = fields[6],
                        compression = fields[7],
                        compressratio = fields[8],
                        quota = fields[9],
                        refquota = fields[10],
                    })
                end
            end

            datasets = newDatasets
            render()
        end
    )
end

local function refreshStatus(pool, token)
    noctalia.runAsync(
        { "zpool", "status", pool },
        function(result)
            if not resultIsCurrent(token, pool) or result.exitCode ~= 0 then
                return
            end

            parseStatusFacts(trim(result.stdout))
            render()
        end
    )
end

local function refreshIo(pool, token)
    noctalia.runAsync(
        { "zpool", "iostat", "-H", "-y", pool, "1", "1" },
        function(result)
            if not resultIsCurrent(token, pool) or result.exitCode ~= 0 then
                return
            end

            local fields = splitTabs(trim(result.stdout))

            if #fields >= 7 then
                io = {
                    readOps = fields[4],
                    writeOps = fields[5],
                    readBandwidth = fields[6],
                    writeBandwidth = fields[7],
                }
            end

            render()
        end
    )
end

local function refresh()
    if not isOpen or selectedPool == nil or selectedPool == "" then
        return
    end

    generation += 1

    local token = generation
    local pool = selectedPool
    errorMessage = nil

    refreshSummary(pool, token)
    refreshDatasets(pool, token)
    refreshStatus(pool, token)
    refreshIo(pool, token)
end

function onOpen(context)
    isOpen = true
    selectedPool = noctalia.state.get("selected_pool")

    noctalia.state.set("zpool_panel_open", true)
    noctalia.setUpdateInterval(REFRESH_INTERVAL_MS)

    render()
    refresh()
end

function onClose()
    isOpen = false
    generation += 1
    noctalia.state.set("zpool_panel_open", false)
end

function update()
    if isOpen then
        refresh()
    end
end

function openPluginSettings()
    noctalia.openSettings()
end

function closePanel()
    panel.close()
end

noctalia.state.watch("selected_pool", function(value)
    if type(value) ~= "string" or value == "" then
        return
    end

    selectedPool = value

    if isOpen then
        resetPoolData()
        render()
        refresh()
    end
end)
