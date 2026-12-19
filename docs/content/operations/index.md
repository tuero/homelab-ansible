# Operations

- [Backups](backups.md): what is protected and how, the daily services appdata
  archive, and Proxmox template and VM backups.
- [Recovery](recovery.md): runbooks for rebuilding the services VM (blank or
  restored), the infra VM, and the whole lab after a Proxmox reinstall.
- [Manual Steps](manual-steps.md): everything Ansible does not do.

## Before Risky Changes

- [ ] Run and verify `service-appdata-backup.service` on Ardougne.
- [ ] Confirm `/mnt/service-backups/ardougne/appdata/.last-success` is current.
- [ ] Take a Proxmox VM backup if the change affects the guest OS, drivers, or
      disks.
- [ ] Record any new service in the
      [Service Catalog](../architecture/inventory.md#service-catalog).
- [ ] Add new stateful Compose projects and appdata directories to the backup
      and restore lists.
