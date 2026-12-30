--!nonstrict
-- Shared by the bar and panel; each entry caches detection for its lifetime.
local M = {}
local detected = nil
local function trim(value)
    return noctalia.string.trim(value or "")
end
local function run(args, callback)
    local accepted = noctalia.runAsync(args, callback)
    if not accepted then callback({ exitCode = 1, stderr = "Could not start " .. args[1] }) end
end

M.detectCommand = [[
init=$(readlink /proc/1/exe 2>/dev/null)
case "$init" in
    */systemd) printf 'systemd\n'; exit 0 ;;
    */runit|*/runit-init) printf 'runit\n'; exit 0 ;;
esac
IFS= read -r init < /proc/1/comm
case "$init" in
    systemd) printf 'systemd\n' ;;
    runit|runit-init) printf 'runit\n' ;;
    *) printf 'Unsupported init system: %s\n' "$init" >&2; exit 1 ;;
esac
]]

function M.detect(callback)
    if detected ~= nil then callback(detected) return end
    run({ "sh", "-c", M.detectCommand }, function(result)
        local value = trim(result.stdout)
        if not result.timedOut and result.exitCode == 0 and (value == "systemd" or value == "runit") then
            detected = value
            callback(value)
        else
            callback(nil, trim(result.stderr) ~= "" and trim(result.stderr) or "Could not detect the init system")
        end
    end)
end

-- No service names are interpolated into shell code. Only active service trees
-- are scanned, never /etc/sv (which also contains disabled services).
M.runitCommand = [[
export LC_ALL=C
command -v sv >/dev/null 2>&1 || { printf 'sv is not installed\n' >&2; exit 1; }
seen=''
scan() {
    scope=$1
    root=$2
    [ -d "$root" ] || return 0
    canonical=$(readlink -f "$root") || return 0
    case "
$seen
" in *"
$canonical
"*) return 0 ;; esac
    seen="$seen
$canonical"
    if [ ! -r "$root" ] || [ ! -x "$root" ]; then
        printf '%s\twarning: %s: service directory is not readable\n' "$scope" "$root"
        return 0
    fi
    for service in "$root"/*; do
        [ -d "$service" ] || [ -L "$service" ] || continue
        output=$(sv status "$service" 2>&1)
        printf '%s\t%s\n' "$scope" "$output"
    done
}
if [ ! -d /var/service ]; then
    printf 'system\twarning: /var/service: active service directory is missing\n'
fi
scan system /var/service
if [ -n "${SVDIR:-}" ]; then scan user "$SVDIR"; fi
scan user "$HOME/service"
scan user "${XDG_CONFIG_HOME:-$HOME/.config}/service"
]]

function M.parseRunit(stdout)
    local units, errors = {}, {}
    for line in (stdout or ""):gmatch("[^\r\n]+") do
        local scope, status = line:match("^(%w+)\t(.*)$")
        if scope == nil then
            table.insert(errors, line)
        else
            local name = status:match("^%w+:%s+(.-):%s") or "Unknown service"
            local issue = false
            local unknown = false
            for part in status:gmatch("[^;]+") do
                part = trim(part)
                -- 'normally up' alone also appears after intentional `sv down`.
                -- 'want up' reflects the supervisor's actual desired state.
                if part:match("^down:") and part:find("want up", 1, true) then issue = true end
                local missingSupervisor = part:match("^fail:") and part:find("runsv not running", 1, true)
                if missingSupervisor then issue = true end
                if part:match("^warning:") or (part:match("^fail:") and not missingSupervisor) then unknown = true end
            end
            if issue then
                table.insert(units, {
                    name = name:match("([^/]+)$") or name,
                    scope = scope,
                    description = name,
                    details = status,
                })
            end
            if unknown then table.insert(errors, scope .. ": " .. status) end
            if not status:match("^run:") and not status:match("^down:") and not status:match("^finish:") and not issue and not unknown then
                table.insert(errors, scope .. ": " .. status)
            end
        end
    end
    return units, errors
end

function M.list(callback)
    M.detect(function(backend, message)
        if backend == nil then callback({ backend = nil, units = {}, errors = { message } }) return end
        if backend == "runit" then
            run({ "sh", "-c", M.runitCommand }, function(result)
                local units, errors = M.parseRunit(result.stdout)
                if result.timedOut or result.exitCode ~= 0 then
                    table.insert(errors, "Could not check runit services: " .. trim(result.stderr))
                end
                callback({ backend = backend, units = units, errors = errors })
            end)
            return
        end
        local units, errors = {}, {}
        local pending = 2
        for _, scope in ipairs({ "system", "user" }) do
            run({ "systemctl", "--" .. scope, "--no-pager", "--plain", "--no-legend", "list-units", "--state=failed" }, function(result)
                if result.timedOut or result.exitCode ~= 0 then
                    table.insert(errors, "Could not check " .. scope .. " units: " .. trim(result.stderr))
                else
                    for line in (result.stdout or ""):gmatch("[^\r\n]+") do
                        local name, description = line:match("^%s*(%S+)%s+%S+%s+failed%s+%S+%s*(.*)$")
                        if name then table.insert(units, { name = name, description = description, scope = scope }) end
                    end
                end
                pending = pending - 1
                if pending == 0 then callback({ backend = backend, units = units, errors = errors }) end
            end)
        end
    end)
end

return M
