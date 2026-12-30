--!nonstrict
local M = {}

M.CONNECTIONS = {
  { uri = "qemu:///system", label = "system" },
  { uri = "qemu:///session", label = "session" },
}

M.STATE_RUNNING = 1
M.STATE_BLOCKED = 2
M.STATE_PAUSED = 3
M.STATE_SHUTDOWN = 4
M.STATE_SHUTOFF = 5
M.STATE_CRASHED = 6
M.STATE_SUSPENDED = 7

local STATE_KEYS = {
  [0] = "state.none",
  [1] = "state.running",
  [2] = "state.blocked",
  [3] = "state.paused",
  [4] = "state.shutdown",
  [5] = "state.shutoff",
  [6] = "state.crashed",
  [7] = "state.suspended",
}

local function trim(value)
  return noctalia.string.trim(value or "")
end

local function unquote(value)
  local text = trim(value)
  return text:match("^'(.*)'$") or text:match('^"(.*)"$') or text
end

function M.isRunning(state)
  return state == M.STATE_RUNNING or state == M.STATE_BLOCKED
end

function M.isActive(state)
  return M.isRunning(state) or state == M.STATE_PAUSED
end

function M.stateName(state)
  local key = STATE_KEYS[state]
  return key and noctalia.tr(key) or string.format(noctalia.tr("state.unknown"), tostring(state))
end

function M.stateColor(state)
  if M.isRunning(state) then
    return "primary"
  end
  if state == M.STATE_PAUSED or state == M.STATE_SHUTDOWN or state == M.STATE_SUSPENDED then
    return "secondary"
  end
  if state == M.STATE_CRASHED then
    return "error"
  end
  return "outline"
end

function M.stateRank(state)
  if M.isRunning(state) then return 1 end
  if state == M.STATE_PAUSED then return 2 end
  if state == M.STATE_SHUTDOWN or state == M.STATE_SUSPENDED then return 3 end
  if state == M.STATE_CRASHED then return 4 end
  return 5
end

function M.parseDomstats(stdout, connection)
  local domains = {}
  local current = nil

  for line in (stdout or ""):gmatch("[^\r\n]+") do
    local text = trim(line)
    local name = text:match("^Domain:%s*'(.+)'$")
    if name then
      current = {
        name = name,
        uri = connection.uri,
        connection = connection.label,
        stats = {},
      }
      table.insert(domains, current)
    elseif current then
      local key, value = text:match("^([^=]+)=(.*)$")
      if key then
        current.stats[trim(key)] = unquote(value)
      end
    end
  end

  return domains
end

function M.parseDominfo(stdout)
  local info = {}
  for line in (stdout or ""):gmatch("[^\r\n]+") do
    local key, value = line:match("^%s*([^:]+):%s*(.-)%s*$")
    if key then
      info[trim(key)] = trim(value)
    end
  end
  return {
    uuid = info["UUID"],
    vcpus = tonumber(info["CPU(s)"]),
    usedMemory = info["Used memory"],
  }
end

local function isRelevantIPv4(ip)
  if ip == "0.0.0.0" or ip == "255.255.255.255" then
    return false
  end
  if tonumber(ip:match("^(%d+)%.") or "") == 127 then
    return false
  end
  return ip:match("^%d+%.%d+%.%d+%.%d+$") ~= nil
end

function M.parseIps(stdout)
  local addresses, seen = {}, {}
  for line in (stdout or ""):gmatch("[^\r\n]+") do
    local family, address = line:match("^%s*%S+%s+%S+%s+(ipv[46])%s+(%S+)%s*$")
    if family == "ipv4" and address then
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

function M.queryDomstats(flags, callback)
  local results = {}
  local pending = #M.CONNECTIONS

  local function done()
    pending = pending - 1
    if pending == 0 then
      callback(results)
    end
  end

  for index, connection in ipairs(M.CONNECTIONS) do
    local args = { "virsh", "-c", connection.uri, "domstats", "--raw" }
    for _, flag in ipairs(flags) do
      table.insert(args, flag)
    end

    local accepted = noctalia.runAsync(args, function(result)
      results[index] = result
      done()
    end)

    if not accepted then
      results[index] = { exitCode = 1, timedOut = false, stdout = "", stderr = "Could not start virsh" }
      done()
    end
  end
end

return M
