# Recovery

Pick the runbook that matches the situation:

| Situation | Runbook |
| --- | --- |
| New services VM, start with blank apps | [Fresh services VM without restore](#fresh-services-vm-without-configuration-restore) |
| New services VM, keep app configuration | [Recover a fresh services VM](#recover-a-fresh-services-vm) |
| Existing services VM is broken | [In-place services recovery](#in-place-services-recovery) |
| Infra VM lost | [Recover a fresh infra VM](#recover-a-fresh-infra-vm) |
| Proxmox reinstalled | [Full rebuild](#full-rebuild-after-reinstalling-proxmox) |

## Fresh Services VM Without Configuration Restore

1. Create or restore the services VM in Proxmox with its expected address, and
   confirm SSH access.
2. Run the full services play:

    ```bash
    ./run.sh --limit services_servers
    ```

3. Complete [Manual Steps › Services VM Starting Blank](manual-steps.md#services-vm-starting-blank).
4. Verify the [Service Catalog](../architecture/inventory.md#service-catalog).
5. Verify `service-appdata-backup.timer` and take an on-demand backup.

This does not run `service_appdata_restore`: it is tagged `never` and requires
explicit authorization.

## Recover a Fresh Services VM

Use this when moving to a new services VM or rebuilding after data loss, so the
latest TrueNAS appdata archive becomes the new VM's configuration.

!!! danger "Fresh VMs only"
    The restore role refuses to run when `/srv/docker/appdata` contains data,
    Docker containers are running, a backup is active, or the published archive
    is incomplete or inconsistent. It never merges with or replaces existing
    appdata. Do not bypass these checks.

1. Recreate or restore the services VM in Proxmox. Confirm it is reachable at
   its inventory address with the Cloud-Init `tuero` user.
2. Install only the base OS configuration and TrueNAS mounts — **not** Docker or
   the service stacks:

    ```bash
    ./run.sh --limit services_servers --tags common,storage
    ```

3. Run the read-only preflight. It checks the CIFS mount, `.last-success`, the
   checksum, the manifest/success identity, archive contents, local disk space
   (with a 1 GiB reserve), the appdata target, Docker state, and backup-service
   state:

    ```bash
    ./run.sh \
      --limit services_servers \
      --tags restore \
      --check \
      -e service_restore_enabled=true \
      -e service_restore_confirmation=RESTORE_ardougne_TO_services
    ```

4. Run the restore. It extracts into a sibling staging directory under
   `/srv/docker`, validates the required directories, and atomically publishes
   `/srv/docker/appdata`, writing `/srv/docker/.last-appdata-restore.yml`:

    ```bash
    ./run.sh \
      --limit services_servers \
      --tags restore \
      -e service_restore_enabled=true \
      -e service_restore_confirmation=RESTORE_ardougne_TO_services
    ```

5. Recreate Docker, the NVIDIA runtime, Compose files, the `proxy` network,
   generated env files, and the containers:

    ```bash
    ./run.sh --limit services_servers --tags docker,nvidia,arr,downloads,proxy,monitoring
    ```

6. Verify:

    ```bash
    ssh tuero@ardougne.tuerolab.ca
    docker compose --project-directory /srv/docker/compose/arr ps
    docker compose --project-directory /srv/docker/compose/downloads ps
    docker compose --project-directory /srv/docker/compose/reverse-proxy ps
    docker compose --project-directory /srv/docker/compose/monitoring ps
    cat /srv/docker/.last-appdata-restore.yml
    ```

    Then check the applications: *arr settings and indexers; Plex ownership,
    library paths, and playback; Jellyfin users, libraries, and NVIDIA playback;
    Seerr users, requests, and integrations; Tautulli history and Plex
    connection; qBittorrent login and forwarded port; Gluetun VPN egress; media
    access; Caddy HTTPS; Homepage indicators; Uptime Kuma monitors and
    notifications; appdata ownership.

7. Enable scheduled backups only after validation:

    ```bash
    ./run.sh --limit services_servers --tags backups
    ```

8. Trigger one backup and verify its checksum on TrueNAS before treating the
   VM as recovered.

### What the archive restores

No web UI reconfiguration should be needed. The archive contains:

- qBittorrent credentials, preferences, categories, and download settings
- Gluetun state
- Radarr, Sonarr, Bazarr, and Prowlarr databases and settings, including
  indexers, download clients, media roots, and app links
- Plex settings, library metadata, and watch history (a claimed server needs no
  new claim token)
- Jellyfin users, library metadata, watch history, and transcoding settings
- Seerr users, requests, and integrations
- Plex Auto Languages state
- Tautulli settings, Plex connection, and history
- Caddy certificates and runtime state
- Homepage configuration (re-rendered by Ansible anyway)
- Uptime Kuma account, monitors, notifications, status pages, and history

PIA and Cloudflare credentials and `plex.env` are regenerated from the Vault,
so the Vault values must still be valid.

## In-Place Services Recovery

The restore role does not support a services VM with existing appdata or running
containers. For an in-place incident, restore a Proxmox VM backup first. If that
is unsuitable, preserve the affected `/srv/docker/appdata`, write a separate
recovery plan, and test it on a disposable VM before touching production.

## Recover a Fresh Infra VM

A fresh Ansible run recreates AdGuard Home (with its admin account and DNS
rewrites), Tailscale, IP forwarding, and the subnet and exit-node
advertisements. The only intended manual step is Tailscale enrollment, because
the node identity was local to the old VM.

1. Recreate or restore VM `102` on Prifddinas from template `9000` with static
   address `192.168.2.211/24`, gateway and DNS `192.168.2.1`, and NIC MAC
   `02:24:11:3C:91:94` (see [Proxmox › Create a VM](../infrastructure/proxmox.md#create-a-vm)).
   Confirm LAN SSH access or use the Proxmox console.
2. If Lumbridge was the modem's DNS, switch the Bell modem to automatic DNS
   until step 8 passes.
3. Configure the whole infra VM:

    ```bash
    ./run.sh --limit infra_servers
    ```

    AdGuard is fully configured; Tailscale is installed but not yet joined.

4. Enroll the node from the LAN or the Proxmox console:

    ```bash
    ssh tuero@192.168.2.211
    sudo tailscale up
    tailscale status
    ```

    Open the printed URL and authenticate.

5. Rerun the Tailscale role so it applies the advertisements:

    ```bash
    ./run.sh --limit infra_servers --tags tailscale
    ```

6. In the Tailscale admin console, approve subnet `192.168.2.0/24` and exit-node
   use, then remove the old node once the new one is healthy.
7. Confirm split DNS still sends `tuerolab.ca` to `192.168.2.211`. If it was
   lost, recreate the nameserver with **Restrict to search domain**
   `tuerolab.ca` and **Use with exit node**, and keep MagicDNS on.
8. Verify DNS and remote access:

    ```bash
    dig @192.168.2.211 varrock.tuerolab.ca +short
    dig @192.168.2.211 ardougne.tuerolab.ca +short
    dig @192.168.2.211 example.com +short
    ssh tuero@ardougne.tuerolab.ca
    ```

9. Set the Bell modem's primary DNS back to `192.168.2.211` and verify client
   resolution.

AdGuard settings changed in the UI (upstreams, client groups, blocklists) are
not recovered. Put anything required into Ansible.

## Full Rebuild After Reinstalling Proxmox

Assuming TrueNAS, `pve-compute`, the repository, the encrypted Vault, and the
appdata archive survived:

1. Install and update Proxmox ([Proxmox](../infrastructure/proxmox.md)).
2. Reconnect `pve-compute` and confirm backups and images are visible.
3. Restore template `9000`, or recreate it from the Ubuntu cloud image.
4. Restore whole VMs where dumps exist; otherwise clone fresh VMs.
5. Recreate Cloud-Init addresses or DHCP reservations.
6. Reconfigure IOMMU/VFIO on the host and attach the GPU (Varrock on
   Keldagrim, Ardougne on Prifddinas).
7. Verify SSH from the controller.
8. Run `./run.sh --limit gpu_servers` for Varrock.
9. Recover Lumbridge with [Recover a Fresh Infra VM](#recover-a-fresh-infra-vm).
10. Rebuild Ardougne with either
    [the blank path](#fresh-services-vm-without-configuration-restore) or
    [the restore path](#recover-a-fresh-services-vm).
11. Verify DNS, HTTPS, VPN routing, Jupyter/CUDA, GPU transcoding, timers, and
    service state.
