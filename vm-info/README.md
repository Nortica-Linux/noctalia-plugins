# VM Info

Noctalia v5 bar plugin for QEMU/KVM virtual machines managed through libvirt/virsh.

## Features

- Single compact bar icon.
- Automatically checks both `qemu:///system` and `qemu:///session`.
- Native Noctalia details panel.
- Opens near the clicked widget using screen-bounded floating placement, including on short side bars.
- Shows VM state, vCPU count, memory usage, relevant IPv4 addresses, disks, UUID, and libvirt connection.
- IPv4 discovery tries QEMU guest agent, libvirt DHCP leases, then ARP.
- Filters IPv6, loopback (`127.0.0.0/8`), `0.0.0.0`, and broadcast addresses.

## Install

Copy the plugin directory to:

```text
~/.local/share/noctalia/plugins/vm-info/
```

Then reload Noctalia:

```bash
noctalia msg config-reload
```

Widget type:

```toml
[widget.vm-info]
type = "foelkdavid/vm-info:status"
```
