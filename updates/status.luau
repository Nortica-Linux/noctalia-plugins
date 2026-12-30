--!nonstrict
local REFRESH_MS = 3600000
local RETRY_MS = 300000
local TIMEOUT_MS = 60000

-- Refresh private APT lists without sudo or modifying /var/lib/apt/lists.
local APT_CHECK = [[
set -eu
export LC_ALL=C
cache="${XDG_CACHE_HOME:-$HOME/.cache}/nortica-updates/apt"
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

local DEFAULT_UPGRADE = [[
sudo apt update && sudo apt upgrade && { ! command -v flatpak >/dev/null 2>&1 || flatpak update; }; exec "${SHELL:-/usr/bin/zsh}"
]]

local busy = false
local counts = {}
local errors = {}
local stale = {}
local launchError = false

local function render()
  local total = 0
  for _, count in pairs(counts) do
    total = total + count
  end

  local failed = #errors > 0
  local hasFlatpak = noctalia.commandExists("flatpak")
  local complete = counts.APT ~= nil and (not hasFlatpak or counts.Flatpak ~= nil)

  barWidget.setGlyph("download")
  barWidget.setGlyphColor((failed or launchError) and "error" or (total > 0 and "primary" or "outline"))

  local text = tostring(total)
  if busy then
    text = "…"
  elseif failed then
    text = complete and (tostring(total) .. "*") or "?"
  end
  barWidget.setText(text)

  local lines = {}
  if busy then
    table.insert(lines, "Checking for updates…")
  elseif failed then
    table.insert(lines, complete and "Last known update count (stale)" or "Update count unavailable")
  elseif total == 0 then
    table.insert(lines, "System is up to date")
  elseif total == 1 then
    table.insert(lines, "1 update available")
  else
    table.insert(lines, string.format("%d updates available", total))
  end

  if counts.APT ~= nil then
    table.insert(lines, "APT: " .. counts.APT .. (stale.APT and " (last check)" or ""))
  end
  if counts.Flatpak ~= nil then
    table.insert(lines, "Flatpak: " .. counts.Flatpak .. (stale.Flatpak and " (last check)" or ""))
  end
  for _, message in ipairs(errors) do
    table.insert(lines, message)
  end
  if failed then
    table.insert(lines, "Retrying in 5 minutes")
  end
  if launchError then
    table.insert(lines, "Couldn’t start the upgrade terminal.")
  end
  table.insert(lines, "Left-click: upgrade · Right-click: refresh")

  barWidget.setTooltip(table.concat(lines, "\n"))
end

function update()
  if busy then
    return
  end

  noctalia.setUpdateInterval(REFRESH_MS)
  busy = true
  errors = {}
  stale = {}
  render()

  local checks = {
    { name = "APT", args = { "sh", "-c", APT_CHECK } },
  }
  if noctalia.commandExists("flatpak") then
    table.insert(checks, {
      name = "Flatpak",
      args = { "flatpak", "remote-ls", "--system", "--updates", "--columns=ref" },
    })
  end

  local pending = #checks
  for _, check in ipairs(checks) do
    local function completed(result)
      if result.exitCode ~= 0 or result.timedOut or result.stdoutTruncated then
        stale[check.name] = true
        local reason = result.timedOut and "timed out"
          or (result.stdoutTruncated and "output truncated" or ("exit " .. tostring(result.exitCode)))
        local detail = (result.stderr or ""):match("E:[^\r\n]+") or (result.stderr or ""):match("[^\r\n]+")
        table.insert(errors, check.name .. ": " .. reason .. (detail and (" — " .. detail:sub(1, 240)) or ""))
      else
        local count = 0
        for line in (result.stdout or ""):gmatch("[^\r\n]+") do
          if check.name == "APT" then
            if line:match("^%S+/%S+%s") then
              count = count + 1
            end
          elseif line:match("%S") then
            count = count + 1
          end
        end
        counts[check.name] = count
      end

      pending = pending - 1
      if pending == 0 then
        busy = false
        noctalia.setUpdateInterval(#errors > 0 and RETRY_MS or REFRESH_MS)
        render()
      end
    end

    if not noctalia.runAsync(check.args, completed, TIMEOUT_MS) then
      completed({ exitCode = 1 })
    end
  end
end

function onRightClick()
  update()
end

function onClick()
  local custom = noctalia.string.trim(noctalia.getConfig("command") or "")
  local args = custom ~= ""
    and { "sh", "-c", custom }
    or { "alacritty", "-e", "sh", "-c", DEFAULT_UPGRADE }

  launchError = not noctalia.runAsync(args)
  if launchError then
    noctalia.notifyError("Couldn’t start the upgrade terminal.")
  end
  render()
end
