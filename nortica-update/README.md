# Nortica Update

Check hourly for new Nortica Linux releases using `nortica --check` and run `sudo nortica --update` in Alacritty when an update is available.

## Plugin

| Field | Value |
| --- | --- |
| ID | `nortica/nortica-update` |
| Entries | Bar widget `status` |

## Usage

Add **Nortica Update** to your bar. The icon stays muted while your system is up to date. When a newer verified release is published, the icon highlights with the new version number and sends a single notification. Left-click to run `sudo nortica --update` in Alacritty; right-click to check immediately.

## Requirements

`nortica` and `alacritty` (included on Nortica Linux).
