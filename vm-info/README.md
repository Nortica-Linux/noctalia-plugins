# VM Info

Monitor QEMU/KVM virtual machines across `qemu:///system` and `qemu:///session` with a bar indicator and details panel.

## Plugin

| Field | Value |
| --- | --- |
| ID | `nortica/vm-info` |
| Entries | Bar widget `status`, panel `details` |

## Usage

Add **VM Info** to your bar. Click the server icon to inspect each VM's state, vCPU count, memory usage, IPv4 addresses (via guest agent, DHCP lease, or ARP), disks, and UUID.

## Requirements

`virsh` (`libvirt-clients`) and access to `qemu:///system` or `qemu:///session`.
