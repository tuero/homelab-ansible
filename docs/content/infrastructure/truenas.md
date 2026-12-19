# TrueNAS

TrueNAS on **Falador** (`192.168.2.234`) provides storage to Proxmox and the
Ubuntu guests. Use `https://truenas.tuerolab.ca` for the web UI on the LAN or
through Tailscale (Caddy restricts it to those ranges). `falador.tuerolab.ca`
is the direct host name, and `http://192.168.2.234:81` is the direct recovery
URL.

## Shares Used by the Homelab

| Share | Consumer | Mount / use |
| --- | --- | --- |
| `backup` | Varrock | `/mnt/backup` |
| `projects` | Varrock | `/mnt/projects` (CIFS `mfsymlinks`) |
| `media` | Ardougne | `/mnt/media` |
| `service-backups` | Ardougne | `/mnt/service-backups` (root-only) |
| `pve-compute` | Proxmox hosts | Cloud images and `vzdump` files |

Ansible expects TrueNAS at `homelab_ips.truenas`, SMB `3.1.1`, the SMB user
`tuero`, and the password in `vault_truenas_smb_password`. The
`truenas_mounts` role creates mountpoints, a root-only credentials file, and
`/etc/fstab` entries with systemd automount. It does **not** create datasets,
shares, users, or ACLs.

### `service-backups`

This share holds the Ardougne appdata archive, which contains application
secrets such as Uptime Kuma notification webhooks and *arr API keys. Ardougne
mounts it as `root:root` with file mode `0600` and directory mode `0700`.
Configure a matching TrueNAS SMB ACL and do not expose this share to ordinary
users. TrueNAS snapshots of this dataset provide backup history, because Ansible
keeps only the latest archive.

### `projects`

`projects` is the canonical, snapshot-protected copy of source trees used by
[Project Workspace Sync](../services/gpu.md#project-workspace-sync) on Varrock.

## Users and Permissions

`tuero` is the main user. Set dataset ownership and ACLs according to each
share's consumers rather than applying one ACL everywhere. Where other users
need access, add the appropriate group ACE and verify access from the consuming
VM.

Dataset ownership and an `@owner` ACE do not recursively change the owner of
existing children. Files copied in from a TrueNAS root shell can remain owned by
`root`, or keep their source ACLs, even though new files created over SMB are
writable. After importing into `projects`, inspect and repair ownership in the
TrueNAS shell before using it from Varrock:

```bash
ls -ld /mnt/<pool>/projects /mnt/<pool>/projects/<project>
getfacl /mnt/<pool>/projects/<project>
chown -R tuero /mnt/<pool>/projects
```

Replace `<pool>` with the pool name. The recursive `chown` makes the existing
`@owner` full-control ACE apply to `tuero`. If imported children still have
explicit or non-inheriting ACL entries that deny access, use the TrueNAS ACL
editor to reapply the `projects` dataset ACL recursively; review it first,
because this replaces the child ACLs. Verify from Varrock by creating and
deleting a temporary file *inside* an imported project, not only at the share
root.

## Migrating Datasets to a New TrueNAS System

- Take fresh snapshots and leave the old system unchanged until the migration
  is verified.
- Prefer TrueNAS snapshot replication (ZFS send/receive). It preserves numeric
  UID/GID ownership, modes, ACLs, extended attributes, symlinks, dataset
  properties, and snapshots.
- Do not migrate with a root-shell `cp -r`: new objects can become owned by
  `root`, and native symlinks can be incompatible with Varrock's `mfsymlinks`
  CIFS mount.
- Back up and restore the TrueNAS configuration where appropriate, including
  local users and SMB configuration. Recheck networking before applying a
  configuration from different hardware.
- Confirm `tuero` has the same numeric UID and GID on both systems with
  `id tuero`; ZFS preserves numeric IDs, so matching names are not enough.
- Preserve encryption keys and recovery material separately before replicating
  encrypted datasets.
- Recreate or verify each share, path, ACL, and consumer in
  [Shares Used by the Homelab](#shares-used-by-the-homelab).
- Compare numeric ownership with `ls -ln` and inspect representative ACLs with
  `getfacl` on both systems.
- From Varrock, create and delete a temporary directory in `/mnt/projects`,
  modify an imported file, and read and delete representative symlinks.
- From Ardougne, verify the `media` and `service-backups` mounts; from Proxmox,
  reconnect `pve-compute`.
- Confirm snapshot, retention, replication, scrub, SMART, and alert schedules on
  the new system before retiring the old one.
