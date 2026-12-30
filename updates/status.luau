--!nonstrict
local busy = false
local counts = {}
local errors = {}
local launchError = false
local stale = {}

-- Refresh private lists without sudo or changing the system APT lists.
local aptCommand = [[
set -eu
export LC_ALL=C
cache="${XDG_CACHE_HOME:-$HOME/.cache}/noctalia-update-counter/apt"
mkdir -p "$cache/lists/partial"
config=$(mktemp "$cache/check.XXXXXX")
trap 'rm -f "$config"' EXIT HUP INT TERM
cat > "$config" <<'EOF'
#clear APT::Update::Pre-Invoke;
#clear APT::Update::Post-Invoke;
#clear APT::Update::Post-Invoke-Success;
EOF
set -- -c "$config" -o "Dir::State::lists=$cache/lists" \
    -o 'Dir::Cache::pkgcache=' -o 'Dir::Cache::srcpkgcache=' \
    -o APT::Update::Error-Mode=any -o Acquire::Retries=1 \
    -o Acquire::http::Timeout=20 -o Acquire::https::Timeout=20
apt-get "$@" update -qq >&2
apt "$@" list --upgradable
]]

local function render()
    local total = 0
    for _, count in pairs(counts) do total = total + count end
    local failed = #errors > 0
    barWidget.setGlyph("download")
    barWidget.setGlyphColor((failed or launchError) and "error" or (total > 0 and "primary" or "outline"))
    local complete = counts.APT ~= nil and (not noctalia.commandExists("flatpak") or counts.Flatpak ~= nil)
    barWidget.setText(busy and "…" or (failed and (complete and tostring(total) .. "*" or "?") or tostring(total)))
    local lines = { busy and "Checking for updates…" or string.format("%d available updates", total) }
    if counts.APT ~= nil then table.insert(lines, "APT: " .. counts.APT .. (stale.APT and " (last successful check)" or "")) end
    if counts.Flatpak ~= nil then table.insert(lines, "Flatpak: " .. counts.Flatpak .. (stale.Flatpak and " (last successful check)" or "")) end
    for _, message in ipairs(errors) do table.insert(lines, message) end
    if failed then
        lines[1] = complete and "Last known update count (stale)" or "Update count unavailable"
        table.insert(lines, "Retrying in 5 minutes")
    end
    if launchError then table.insert(lines, "Could not open Alacritty") end
    table.insert(lines, "Checks hourly · Left-click: xu · Right-click: refresh now")
    barWidget.setTooltip(table.concat(lines, "\n"))
end

function update()
    if busy then return end
    noctalia.setUpdateInterval(3600000)
    busy = true
    errors = {}
    stale = {}
    render()
    local checks = {
        { name = "APT", args = { "sh", "-c", aptCommand } },
    }
    if noctalia.commandExists("flatpak") then
        table.insert(checks, { name = "Flatpak", args = { "flatpak", "remote-ls", "--system", "--updates", "--columns=ref" } })
    end
    local pending = #checks
    for _, check in ipairs(checks) do
        local function completed(result)
            if result.exitCode ~= 0 or result.timedOut or result.stdoutTruncated then
                stale[check.name] = true
                local reason = result.timedOut and "timed out" or (result.stdoutTruncated and "output truncated" or "exit " .. tostring(result.exitCode))
                local detail = (result.stderr or ""):match("E:[^\r\n]+") or (result.stderr or ""):match("[^\r\n]+")
                table.insert(errors, check.name .. ": " .. reason .. (detail and " — " .. detail:sub(1, 400) or ""))
            else
                local count = 0
                for line in (result.stdout or ""):gmatch("[^\r\n]+") do
                    if check.name == "APT" then
                        if line:match("^%S+/%S+%s") then count = count + 1 end
                    elseif line:match("%S") then
                        count = count + 1
                    end
                end
                counts[check.name] = count
            end
            pending = pending - 1
            if pending == 0 then
                busy = false
                noctalia.setUpdateInterval(#errors > 0 and 300000 or 3600000)
                render()
            end
        end
        if not noctalia.runAsync(check.args, completed, 60000) then
            completed({ exitCode = 1 })
        end
    end
end

function onRightClick()
    update()
end

function onClick()
    -- Interactive Zsh loads the user's xu alias. Keep the terminal open afterwards.
    launchError = not noctalia.runAsync({ "alacritty", "-e", "zsh", "-ic", "xu; exec zsh" })
    render()
end
