--!nonstrict
local backend = require("./backend.luau")
local manager = nil
local isOpen = false
local generation = 0
local busy = false
local loading = true
local units = {}
local errors = {}

local function label(text, color)
    return ui.label({ text = text, color = color or "on_surface", maxLines = 50 })
end

local function render()
    local body = {}
    for _, message in ipairs(errors) do
        table.insert(body, label(message, "secondary"))
    end
    for _, unit in ipairs(units) do
        table.insert(body, ui.column({ gap = 8, padding = 12, radius = 10, fill = "surface_variant/0.45" }, {
            ui.row({ gap = 8, align = "center" }, {
                ui.label({ text = unit.name, fontWeight = "bold", color = "error", flexGrow = 1 }),
                label(unit.scope, "outline"),
            }),
            label(unit.description, "on_surface_variant"),
            label(unit.details or "Loading failure details…"),
        }))
    end
    if #units == 0 then
        table.insert(body, label(loading and "Checking services…" or
            (#errors == 0 and "No service issues. All clear." or "Unable to check all services."), "on_surface_variant"))
    end
    panel.render(ui.column({ flexGrow = 1, gap = 0, align = "stretch" }, {
        ui.row({ padding = 14, gap = 10, align = "center" }, {
            ui.glyph({ name = "activity", size = 22, color = #units > 0 and "error" or "outline" }),
            ui.column({ gap = 2, flexGrow = 1 }, {
                ui.label({ text = manager == "runit" and "Runit service issues" or (manager == "systemd" and "Systemd failures" or "Service failures"), fontSize = 18, fontWeight = "bold" }),
                label(loading and "Checking…" or string.format("%d service issues · system and user", #units), "on_surface_variant"),
            }),
            ui.button({ glyph = "close", variant = "ghost", tooltip = "Close", onClick = "closePanel" }),
        }),
        ui.separator({ color = "outline/0.3" }),
        ui.scroll({ flexGrow = 1, gap = 12, padding = 14, align = "stretch" }, body),
    }))
end

local function refresh()
    if busy then return end
    busy = true
    generation += 1
    local token = generation
    local nextUnits = {}
    local nextErrors = {}
    local previousDetails = {}
    for _, unit in ipairs(units) do
        previousDetails[unit.scope .. ":" .. unit.name] = unit.details
    end
    local function current()
        return isOpen and generation == token
    end
    local function loadDetails()
        if not current() then return end
        units = nextUnits
        errors = nextErrors
        loading = false
        table.sort(units, function(a, b)
            return a.scope .. a.name < b.scope .. b.name
        end)
        render()
        local remaining = #units
        if remaining == 0 or manager == "runit" then busy = false return end
        for _, unit in ipairs(units) do
            local function completed(result)
                if not current() then return end
                -- systemctl status returns 3 for failed/inactive units; this is expected.
                local output = noctalia.string.trim(result.stdout or "")
                if not result.timedOut and (result.exitCode == 0 or result.exitCode == 3) and output ~= "" then
                    unit.details = output
                    local warning = noctalia.string.trim(result.stderr or "")
                    if warning ~= "" then unit.details ..= "\n" .. warning end
                else
                    unit.details = "Could not read unit details. " .. noctalia.string.trim(result.stderr or "")
                end
                remaining -= 1
                if remaining == 0 then busy = false end
                render()
            end
            local accepted = noctalia.runAsync({ "systemctl", "--" .. unit.scope, "--no-pager", "--full", "--lines=6", "status", "--", unit.name }, completed)
            if not accepted then completed({ exitCode = 1, stderr = "Could not start systemctl." }) end
        end
    end
    backend.list(function(result)
        if not current() then return end
        manager = result.backend
        nextUnits = result.units
        nextErrors = result.errors
        for _, unit in ipairs(nextUnits) do
            unit.details = unit.details or previousDetails[unit.scope .. ":" .. unit.name]
        end
        loadDetails()
    end)
end

function onOpen()
    isOpen = true
    loading = true
    units = {}
    errors = {}
    noctalia.setUpdateInterval(10000)
    render()
    refresh()
end

function onClose()
    isOpen = false
    generation += 1
    busy = false
end

function update()
    if isOpen then refresh() end
end

function closePanel()
    panel.close()
end
