-- Run with Lua 5.4 from the repository root; the backend uses Lua/Luau shared syntax.
noctalia = { string = { trim = function(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end } }
local function module()
    return dofile('systemd-failures/backend.luau')
end
local backend = module()
local units, errors = backend.parseRunit(table.concat({
    'system\trun: /var/service/sshd: (pid 10) 100s',
    'system\tdown: /var/service/broken: 42s, normally up, want up',
    'system\tdown: /var/service/stopped: 42s, normally up',
    'system\tdown: /var/service/disabled: 42s',
    'user\tdown: /home/test/service/manual: 2s, want up',
    'system\trun: /var/service/logger: (pid 20) 10s; down: log: 5s, normally up, want up',
    'system\tfinish: /var/service/finishing: (pid 30) 0s',
    'system\tfail: /var/service/unsupervised: runsv not running',
    'system\twarning: /var/service/private: unable to open supervise/ok: access denied',
    'system\trun: /var/service/log-private: (pid 40) 3s; warning: /var/service/log-private/log: unable to open supervise/ok: access denied',
}, '\n'))
assert(#units == 4, 'Only unexpected down services/loggers and missing supervisors are issues')
assert(#errors == 2, 'Permission problems must remain unknown, not healthy or failed')
assert(units[1].details:find('42s', 1, true))
assert(units[2].scope == 'user')
local empty, emptyErrors = backend.parseRunit('')
assert(#empty == 0 and #emptyErrors == 0)
local detects = 0
noctalia.runAsync = function(args, callback)
    if args[1] == 'sh' then
        detects = detects + 1
        callback({exitCode=0, stdout='systemd\n'})
    elseif args[2] == '--system' then
        callback({exitCode=0, stdout='broken.service loaded failed failed Broken service\n'})
    else
        callback({exitCode=1, stderr='User bus unavailable'})
    end
    return true
end
backend = module()
for _ = 1, 2 do
    backend.list(function(snapshot)
        assert(snapshot.backend == 'systemd')
        assert(#snapshot.units == 1 and #snapshot.errors == 1)
    end)
end
assert(detects == 1, 'Successful detection is cached')
noctalia.runAsync = function(args, callback)
    callback({exitCode=0, stdout=args[3] == backend.detectCommand and 'runit\n' or 'system\tdown: /var/service/test: 3s, normally up, want up\n'})
    return true
end
backend = module()
backend.list(function(snapshot)
    assert(snapshot.backend == 'runit' and #snapshot.units == 1)
end)
noctalia.runAsync = function() return false end
backend = module()
backend.list(function(snapshot)
    assert(snapshot.backend == nil and #snapshot.errors == 1)
end)
print('Backend tests passed')
