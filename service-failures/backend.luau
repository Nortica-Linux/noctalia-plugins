--!nonstrict
local M = {}

local SCOPES = { "system", "user" }

local function trim(value)
  return noctalia.string.trim(value or "")
end

local function run(args, callback)
  if not noctalia.runAsync(args, callback) then
    callback({ exitCode = 1, stderr = "Could not start " .. args[1] })
  end
end

function M.parseFailed(stdout, scope)
  local units = {}
  for line in (stdout or ""):gmatch("[^\r\n]+") do
    local name, description = line:match("^%s*(%S+)%s+%S+%s+failed%s+%S+%s*(.*)$")
    if name then
      table.insert(units, {
        name = name,
        description = trim(description),
        scope = scope,
      })
    end
  end
  return units
end

function M.list(callback)
  local units, errors = {}, {}
  local pending = #SCOPES

  for _, scope in ipairs(SCOPES) do
    run({
      "systemctl", "--" .. scope, "--no-pager", "--plain", "--no-legend",
      "list-units", "--state=failed",
    }, function(result)
      if result.timedOut or result.exitCode ~= 0 then
        local detail = trim(result.stderr)
        table.insert(errors, { scope = scope, detail = detail })
      else
        for _, unit in ipairs(M.parseFailed(result.stdout, scope)) do
          table.insert(units, unit)
        end
      end

      pending = pending - 1
      if pending == 0 then
        table.sort(units, function(a, b)
          if a.scope ~= b.scope then
            return a.scope < b.scope
          end
          return a.name < b.name
        end)
        callback({ units = units, errors = errors })
      end
    end)
  end
end

function M.status(unit, callback)
  run({
    "systemctl", "--" .. unit.scope, "--no-pager", "--full", "--lines=6",
    "status", "--", unit.name,
  }, function(result)
    -- systemctl status exits 3 for failed or inactive units.
    local output = trim(result.stdout)
    if not result.timedOut and (result.exitCode == 0 or result.exitCode == 3) and output ~= "" then
      local warning = trim(result.stderr)
      if warning ~= "" then
        output = output .. "\n" .. warning
      end
      callback(output, nil)
    else
      callback(nil, trim(result.stderr))
    end
  end)
end

return M
