# Updates

Shows the total available APT package and system Flatpak updates at startup and
every hour. System Flatpaks match the `sudo flatpak update` in your `xu` alias.
Click to open Alacritty and run `xu` in interactive Zsh, then keep a shell open.
Right-click to refresh immediately (if a check is already running, it finishes first).

APT fetches fresh package lists into `$XDG_CACHE_HOME/noctalia-update-counter/apt`
(default: `~/.cache/noctalia-update-counter/apt`) before counting updates against
the installed system packages. System APT lists are left untouched; no sudo is
needed. System APT update hooks are disabled for this private refresh.
The widget does not install updates.
Flatpak checks the remote for updates. Failed checks retry after five minutes and
show the error in the tooltip. Previously successful counts are retained: `*`
marks a stale total, while `?` means a complete total is not available yet.
Successful checks return to the hourly schedule.

Enable `foelkdavid/updates` and add this widget to your bar:

```toml
[widget.updates]
type = "foelkdavid/updates:status"
```
