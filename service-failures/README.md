# Service Failures

Monitor failed systemd system and user services from your bar, with an attached details panel.

## Plugin

| Field | Value |
| --- | --- |
| ID | `nortica/service-failures` |
| Entries | Bar widget `status`, panel `details` |

## Usage

Add **Service Failures** to your bar. The icon stays muted while all services are healthy, turns red when a unit fails, and shows a secondary accent if a check fails. Click the icon to view each failed unit's status and recent journal lines. Checks are read-only and refresh every 10 seconds.

## Requirements

`systemctl` (included with systemd on Nortica Linux).
