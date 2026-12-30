# Service Failures

An icon-only Noctalia v5 widget for systemd and runit (including Void Linux). It detects PID 1 when the widget or panel first loads and checks services every 10 seconds.

- Muted when no service issues are found; red when a service needs attention.
- A secondary color indicates that some states could not be checked.
- Click for service details. The panel refreshes every 10 seconds while open.
- Checks are read-only; the plugin never starts, stops, or resets services.

## Systemd

Requires `systemctl`. Checks failed system and user units. The panel shows failure timestamps, exit status, and up to six recent journal lines per unit, where readable. This shows currently failed units, not a history of recovered failures.

## Runit / Void Linux

Requires `sv`, `sh`, and `readlink` (normally present on Void). Scans active services in `/var/service`, plus `$SVDIR` when set, `~/service`, and `${XDG_CONFIG_HOME:-~/.config}/service` when present. Duplicate directories are scanned once. It does not scan disabled definitions in `/etc/sv`.

A service or its logger is flagged when it is **down and wants to be up**, or its supervisor is not running. Intentional stops (`sv down`) and services kept down by a `down` file are not flagged just because they are stopped. A manually started service that subsequently goes down while still wanting to be up is flagged, even with a `down` file.

The panel shows `sv status` output, including elapsed time in the current state and supervisor intent. Runit does not provide systemd's retained failure state, failure history, or centralized journal. Fast crash/restart cycles can fall between polls, and a running process is not an application health check.

Status access uses your current user's permissions. Runit's `sv status` needs access to `supervise/ok` and `supervise/status`; some system services restrict this. In that case the panel shows the access error and the icon indicates incomplete monitoring. No sudo prompts or permission changes are performed.

See the [Void services handbook](https://docs.voidlinux.org/config/services/index.html) and [user services documentation](https://docs.voidlinux.org/config/services/user-services.html).

## Installation

The existing directory and plugin ID are retained so installed widgets keep working. Copy `systemd-failures` into `~/.local/share/noctalia/plugins/`, enable **Service Failures**, and add the widget to your bar:

```toml
[widget.systemd-failures]
type = "foelkdavid/systemd-failures:status"
```

```sh
noctalia msg config-reload
```

## Tests

From the repository root:

```sh
lua5.4 systemd-failures/tests/backend.lua
python3 systemd-failures/tests/scanning.py
noctalia plugins lint systemd-failures
```
