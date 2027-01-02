# Backups

Proxmox VM backups and the services appdata archive solve different problems:
a VM backup restores a whole guest, while the appdata archive restores
application state onto a freshly provisioned services VM.

## Coverage

| Asset | Protection | History | Restore |
| --- | --- | --- | --- |
| Ubuntu Cloud-Init template | Manual `vzdump` to `pve-compute` | Retained dump files | [Below](#cloud-init-template) |
| Active VMs | Manual Proxmox backup | Proxmox storage | [Below](#restore-a-vm-in-proxmox) |
| Ardougne appdata | Daily archive to TrueNAS | One `current` archive; TrueNAS snapshots provide history | [Guarded Ansible restore](recovery.md#recover-a-fresh-services-vm), fresh VM only |
| Compose definitions | Recreated by Ansible | Repository history | Run Ansible |
| Generated secret env files | Recreated from the Vault | Vault / repository | Run Ansible |
| Lumbridge (AdGuard, Tailscale) | Recreated by Ansible | – | [Recover a fresh infra VM](recovery.md#recover-a-fresh-infra-vm) |
| Media library | Lives on TrueNAS, outside VM backups | TrueNAS | TrueNAS |

## Services Appdata Backup

The `service_backups` role installs `service-appdata-backup.timer` on Ardougne.
It runs daily at **04:30** `America/Toronto` (`Persistent=true`, so a missed run
happens at next boot).

```text
Source:      /srv/docker/appdata/
Staging:     /srv/docker/backup-staging/appdata/
Destination: /mnt/service-backups/ardougne/appdata/current/appdata.tar.zst
Marker:      /mnt/service-backups/ardougne/appdata/.last-success
```

### What the script does

1. Triggers the automount and verifies `/mnt/service-backups` is CIFS.
2. Takes an exclusive `flock` to reject overlapping runs.
3. Requires the `arr`, `downloads`, `reverse-proxy`, and `monitoring` Compose
   projects to exist.
4. Records which services in those projects are running.
5. Stops only those services (60-second timeout).
6. Mirrors appdata to local staging with `rsync --delete`.
7. Restarts the services (also on any failure, via a trap). If one does not
   start, the backup continues and exits with status `3` at the end.
8. Checks every expected directory is in staging.
9. Creates a `zstd -19` `tar` archive preserving numeric ownership, modes,
   ACLs, extended attributes, and symlinks.
10. Verifies every expected directory is in the archive, then writes
    `appdata.tar.zst.sha256`, `manifest.yml`, and `success.yml`.
11. Uploads to an `.incoming-<id>` directory, verifies the checksum there, then
    swaps it in as `current`; the previous `current` is put back if publishing
    fails.
12. Writes `.last-success` only after publication succeeds.

Downtime is limited to the local `rsync` to staging; compression and upload
happen after services restart.

### Failure alerts

When the backup service stops, systemd runs
`/usr/local/sbin/service-appdata-backup-notify`, which reports the result to an
Uptime Kuma push monitor. The monitor alerts through Pushover and Discord when:

- a backup fails (reported as down, with the reason)
- the archive was published but a service did not restart (`status 3`)
- no result arrives within 25 hours, for example because the VM or timer is off

Set it up once:

1. In Uptime Kuma, add a monitor of type **Push** named `Appdata backup` with a
   heartbeat interval of `90000` seconds and `0` retries. Enable both
   notifications.
2. Copy the token from its Push URL (the part after `/api/push/`, without the
   query string) into `vault_backup_push_token`.
3. Run `./run.sh --limit services_servers --tags backups`.

Recreating the monitor changes its token, so repeat steps 2 and 3 afterwards.
Without a valid token, backups run but send no alerts. Uptime Kuma runs on the same
VM, so it cannot alert while Ardougne itself is down.

### Layout

```text
/mnt/service-backups/ardougne/appdata/
├── current/
│   ├── appdata.tar.zst
│   ├── appdata.tar.zst.sha256
│   ├── manifest.yml
│   └── success.yml
└── .last-success
```

`manifest.yml` records the backup ID, source host, checksum, appdata size, and
the required service directories. `success.yml` repeats the ID and checksum.
Restore requires all four files to agree.

Ansible keeps **only the latest** archive. The prior `current` exists only while
its replacement is uploaded and verified, so TrueNAS snapshots of the
`service-backups` dataset provide retention.

### Required directories

Both `service_backup_expected_directories` and
`service_restore_expected_directories` list:

```text
plex  jellyfin  seerr  plex-auto-languages  radarr  sonarr  tautulli
bazarr  prowlarr  gluetun  qbittorrent  caddy  homepage  uptime-kuma
```

An archive taken before a service was added lacks its directory and fails the
restore checks. After adding and configuring a service, publish and verify a
new backup.

### What is *not* in the archive

Compose files, generated `.env` files (`plex.env`, `pia.env`,
`cloudflare.env`, `cloudflared.env`), Docker images, `/mnt/media`, Jellyfin's transcode cache, and
host configuration. Compose and env files are regenerated from Ansible and the
Vault. The share is root-only because the archive contains application secrets.

### Verify and run on demand

On Ardougne:

```bash
timedatectl
systemctl list-timers service-appdata-backup.timer
systemctl status service-appdata-backup.service
journalctl -u service-appdata-backup.service
sudo cat /mnt/service-backups/ardougne/appdata/.last-success
sudo sh -c 'cd /mnt/service-backups/ardougne/appdata/current && sha256sum -c appdata.tar.zst.sha256'
```

Before risky service work:

```bash
sudo systemctl start service-appdata-backup.service
sudo systemctl status service-appdata-backup.service
```

## Cloud-Init Template

Back up template `9000`:

```bash
vzdump 9000 \
  --storage pve-compute \
  --mode stop \
  --compress zstd

pvesm list pve-compute --content backup
```

Restore it after confirming VM ID `9000` is free on the target host:

```bash
pvesm list pve-compute --content backup
qmrestore \
  /mnt/pve/pve-compute/dump/vzdump-qemu-9000-YYYY_MM_DD-HH_MM_SS.vma.zst \
  9000 \
  --storage local-lvm

qm config 9000
qm list
```

If the restored VM is not marked as a template, check its configuration and run
`qm template 9000` before cloning.

## Back Up a VM in Proxmox

VM backups are manual. Confirm the VM ID first:

```bash
qm list
VMID=103
```

Stop the VM or use the Proxmox UI backup for the cleanest result. From the CLI:

```bash
vzdump "$VMID" \
  --storage pve-compute \
  --mode snapshot \
  --compress zstd

pvesm list pve-compute --content backup
```

Use `--mode stop` when downtime is acceptable and consistency matters more.
`qemu-guest-agent` should be active, but a VM backup is not a substitute for
application-aware backup verification.

## Restore a VM in Proxmox

Choose an unused target ID; restoring over an existing VM is not part of this
runbook.

```bash
qm list
pvesm list pve-compute --content backup

BACKUP=/mnt/pve/pve-compute/dump/vzdump-qemu-103-YYYY_MM_DD-HH_MM_SS.vma.zst
NEW_VMID=103

qmrestore "$BACKUP" "$NEW_VMID" --storage local-lvm
qm config "$NEW_VMID"
qm start "$NEW_VMID"
```

After restoring:

1. Verify the NIC (and Lumbridge's MAC `02:24:11:3C:91:94`), bridge, and
   Cloud-Init address.
2. Reattach the GPU PCI device for Varrock or Ardougne if missing.
3. Verify SSH and `qemu-guest-agent`.
4. Update `group_vars/all/network.yml` if the address changed.
5. Run the host-group play to reconcile configuration.
6. Verify the services in the [Service Catalog](../architecture/inventory.md#service-catalog).

## Known Limitations

- The appdata restore is fresh-VM-only; there is no automated in-place
  overwrite.
- Ansible keeps only the current appdata archive. History and off-site
  protection depend on TrueNAS snapshots and replication.
- Proxmox VM backups are manual, and Proxmox host configuration is not backed
  up; a host is rebuilt by reinstalling and following [Proxmox](../infrastructure/proxmox.md).
- AdGuard settings made in the UI (other than DNS rewrites, which Ansible owns)
  are not backed up.
