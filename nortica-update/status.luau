--!nonstrict
local REFRESH_MS = 3600000
local RETRY_MS = 900000
local TIMEOUT_MS = 60000

local UPGRADE_CMD = [[sudo nortica --update; exec "${SHELL:-/usr/bin/zsh}"]]

local busy = false
local checked = false
local current = nil
local latest = nil
local summaries = {}
local checkError = nil
local notified = nil

local function trim(value)
  return noctalia.string.trim(value or "")
end

local function parseCheck(stdout)
  local text = stdout or ""
  if text:find("is up to date.", 1, true) then
    return nil, {}
  end

  local _, target = text:match("Nortica%s+(%d+%.%d+%.%d+)%s*%->%s*(%d+%.%d+%.%d+)")
  local items = {}
  for ver, summary in text:gmatch("\n  (%d+%.%d+%.%d+)  ([^\r\n]+)") do
    table.insert(items, ver .. ": " .. trim(summary))
  end

  -- Fallback for pre-v1.5.3 CLI output format.
  if not target then
    for line in text:gmatch("[^\r\n]+") do
      local ver = line:match("^(%d+%.%d+%.%d+)$")
      if ver then
        target = ver
      end
    end
  end

  return target, items
end

local function render()
  local hasUpdate = latest ~= nil

  barWidget.setGlyph(hasUpdate and "refresh-dot" or "refresh")
  barWidget.setGlyphColor(checkError and "error" or (hasUpdate and "primary" or "outline"))
  barWidget.setText(hasUpdate and latest or "")

  local lines = {}
  if busy and not checked then
    table.insert(lines, "Checking for Nortica updates…")
  elseif checkError then
    table.insert(lines, "Couldn’t check for Nortica updates")
    if checkError ~= "" then
      table.insert(lines, checkError)
    end
    table.insert(lines, "Retrying in 15 minutes")
  elseif hasUpdate then
    table.insert(lines, current
      and string.format("Nortica %s → %s available", current, latest)
      or string.format("Nortica %s available", latest))
    for _, line in ipairs(summaries) do
      table.insert(lines, line)
    end
    table.insert(lines, "Left-click: nortica --update · Right-click: check now")
  else
    table.insert(lines, current
      and string.format("Nortica %s is up to date", current)
      or "Nortica is up to date")
    table.insert(lines, "Left-click: nortica --update · Right-click: check now")
  end

  barWidget.setTooltip(table.concat(lines, "\n"))
end

local function finish(interval)
  busy = false
  checked = true
  noctalia.setUpdateInterval(interval)
  render()
end

local function runCheck()
  local function onCheck(result)
    if result.timedOut or result.exitCode ~= 0 then
      local detail = (result.stderr or ""):match("[^\r\n]+") or ""
      checkError = result.timedOut and "Timed out" or detail:sub(1, 240)
      finish(RETRY_MS)
      return
    end

    checkError = nil
    latest, summaries = parseCheck(result.stdout)
    if latest and latest ~= notified then
      notified = latest
      noctalia.notify(
        string.format("Nortica %s available", latest),
        "Click the Nortica Update widget to run nortica --update."
      )
    end
    finish(REFRESH_MS)
  end

  if not noctalia.runAsync({ "nortica", "--check" }, onCheck, TIMEOUT_MS) then
    onCheck({ exitCode = 1, stderr = "Could not start nortica" })
  end
end

function update()
  if busy then
    return
  end

  busy = true
  noctalia.setUpdateInterval(REFRESH_MS)
  render()

  local function onVersion(result)
    if not result.timedOut and result.exitCode == 0 then
      current = trim(result.stdout):match("(%d+%.%d+%.%d+)")
    end
    runCheck()
  end

  if not noctalia.runAsync({ "nortica", "--version" }, onVersion, 10000) then
    runCheck()
  end
end

function onRightClick()
  update()
end

function onClick()
  if not latest then
    noctalia.notify("No updates available")
    return
  end
  if not noctalia.runAsync({ "alacritty", "-e", "sh", "-c", UPGRADE_CMD }) then
    noctalia.notifyError("Couldn’t open Alacritty for nortica --update.")
  end
end
