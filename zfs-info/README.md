# ZFS Info

Monitor ZFS pool health, capacity, live I/O, and datasets from your bar, with an attached details panel.

## Plugin

| Field | Value |
| --- | --- |
| ID | `nortica/zfs-info` |
| Entries | Bar widget `status`, panel `details` |

## Usage

Add **ZFS Info** to your bar. Each ZFS pool appears as a health-colored icon; hover to reveal the pool name and click to open its details panel (overview, scrub status, errors, live I/O, and datasets).

## Settings

| Key | Default | Description |
| --- | --- | --- |
| `show_usage` | `false` | Show pool capacity percentage next to each pool icon. |

## Requirements

`zpool` and `zfs` (`zfsutils-linux`, included on Nortica Linux).
