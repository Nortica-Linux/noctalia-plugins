# Updates

Count available APT and system Flatpak updates hourly and run upgrades in a terminal on click.

## Plugin

| Field | Value |
| --- | --- |
| ID | `nortica/updates` |
| Entries | Bar widget `status` |

## Usage

Add **Updates** to your bar. APT lists are refreshed in a private user cache under `$XDG_CACHE_HOME/nortica-updates/apt` without touching system lists or prompting for `sudo`. Failed checks retry after 5 minutes (`*` marks a stale total, `?` marks an unavailable total).

Left-click to run the upgrade in Alacritty; right-click to refresh immediately.

## Settings

| Key | Default | Description |
| --- | --- | --- |
| `command` | `""` | Custom shell command on click. Leave empty for `sudo apt update && sudo apt upgrade` (plus `flatpak update` when installed) in Alacritty. |

## Requirements

`apt`, `apt-get`, `sh`, and `alacritty` (included on Nortica Linux). `flatpak` is checked automatically when installed.
