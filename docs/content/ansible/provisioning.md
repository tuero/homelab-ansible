# Provisioning

Run every command on the Mac controller from `~/Documents/homelab-ansible`.

## Full Deployment

Test connectivity, then run the whole site:

```bash
ansible all -m ping --ask-vault-pass
./run.sh
```

Or one host group at a time:

```bash
./run.sh --limit gpu_servers
./run.sh --limit infra_servers
./run.sh --limit services_servers
./run.sh --limit 'infra_servers:services_servers'
```

## Targeted Runs

Scope a run to one role with its tag:

```bash
./run.sh --limit infra_servers --tags tailscale
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags arr
./run.sh --limit services_servers --tags downloads
./run.sh --limit services_servers --tags proxy
./run.sh --limit services_servers --tags monitoring
./run.sh --limit services_servers --tags backups
./run.sh --limit gpu_servers --tags jupyter
```

See [Roles and Tags](index.md#roles-and-tags) for the full list.

!!! warning "Tag-only runs assume their prerequisites exist"
    For a fresh VM, run the full host group rather than assembling it from
    individual tags. The one exception is
    [Recover a Fresh Services VM](../operations/recovery.md#recover-a-fresh-services-vm),
    where appdata must be restored before Docker starts any service.

## Fresh VM Expectations

A full run installs software, mounts storage, renders Compose configuration,
creates the shared Docker `proxy` network, and starts services. It does not
restore application state that was created in web UIs.

`service_appdata_restore` carries the `never` and `restore` tags, so it is
skipped unless it is explicitly selected **and** authorized.

- **Blank deployment**: complete
  [Manual Steps › Services VM Starting Blank](../operations/manual-steps.md#services-vm-starting-blank).
- **Recovery**: use
  [Recover a Fresh Services VM](../operations/recovery.md#recover-a-fresh-services-vm).
  The restored appdata includes the web UI configuration.

## Docker Startup and Network Storage

Ardougne prevents Docker from starting until every path in
`docker_required_cifs_mounts` is mounted as CIFS and answers a directory read.
This covers full-site restarts where the VM boots before TrueNAS is ready; the
check retries every 10 seconds instead of relying on a Proxmox startup delay.
See [Docker](../services/docker.md#storage-readiness-gate).

## Verification

```bash
ansible all -m ping --ask-vault-pass

ssh tuero@192.168.2.111 nvidia-smi
ssh tuero@192.168.2.211 systemctl is-active AdGuardHome tailscaled
ssh tuero@192.168.2.212 systemctl is-active docker containerd
ssh tuero@192.168.2.212 nvidia-smi
ssh tuero@192.168.2.212 systemctl list-timers service-appdata-backup.timer
```

Inside each guest, confirm the Proxmox guest agent:

```bash
systemctl is-active qemu-guest-agent
```
