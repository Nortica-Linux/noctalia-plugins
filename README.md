# Nortica Linux plugins for Noctalia

| | Plugin | Summary |
| --- | --- | --- |
| [<img src="issue-reporter/thumbnail.webp" alt="Nortica Ticket" width="180">](issue-reporter/) | **[Nortica Ticket](issue-reporter/)** | Open a new Nortica Linux issue on GitHub. |
| [<img src="nortica-update/thumbnail.webp" alt="Nortica Update" width="180">](nortica-update/) | **[Nortica Update](nortica-update/)** | Check for new Nortica Linux releases and run `nortica --update`. |
| [<img src="service-failures/thumbnail.webp" alt="Service Failures" width="180">](service-failures/) | **[Service Failures](service-failures/)** | Monitor failed systemd system and user services. |
| [<img src="updates/thumbnail.webp" alt="Updates" width="180">](updates/) | **[Updates](updates/)** | Check for APT and Flatpak updates and upgrade in a terminal. |
| [<img src="vm-info/thumbnail.webp" alt="VM Info" width="180">](vm-info/) | **[VM Info](vm-info/)** | Monitor QEMU/KVM virtual machines via libvirt. |
| [<img src="zfs-info/thumbnail.webp" alt="ZFS Info" width="180">](zfs-info/) | **[ZFS Info](zfs-info/)** | Monitor ZFS pool health, capacity, I/O and datasets. |

## Add the source

In Noctalia’s plugin settings, add a Git source named `Nortica` with this URL (preconfigured on Nortica Linux v1.5.1+):

```text
https://github.com/Nortica-Linux/noctalia-plugins
```

Enable the plugins you want and add them to your bar.
