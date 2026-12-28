# Manual Steps

Everything on this page is outside Ansible's control.

## Proxmox Hosts

- Install Proxmox and configure repositories, networking, and storage
  ([Proxmox](../infrastructure/proxmox.md)).
- Attach the TrueNAS `pve-compute` storage.
- Restore or create the Ubuntu Cloud-Init template `9000`.
- Create or restore each VM with its ID and static address.
- Enable the QEMU Guest Agent option on each VM.
- Enable IOMMU/VFIO and attach the GPU: RTX 3090 to Varrock on Keldagrim,
  GTX 1660 to Ardougne on Prifddinas.
- Create the API token `api@pam!homepage` on each host for the Homepage Proxmox
  widgets, and store the secrets in the Vault.

## TrueNAS

- Create the datasets and SMB shares in
  [TrueNAS › Shares](../infrastructure/truenas.md#shares-used-by-the-homelab).
- Configure users, ACLs, and share permissions; keep `service-backups`
  root-only.
- Protect media, service backups, the Ansible repository, and Proxmox dumps with
  snapshots, retention, and replication.

## Infra VM

- Complete `sudo tailscale up` on first enrollment, then rerun the Tailscale
  role ([Infra VM](../services/infra.md#tailscale)).
- Approve subnet `192.168.2.0/24` and exit-node use in the Tailscale admin
  console.
- Configure Tailscale split DNS for `tuerolab.ca` through `192.168.2.211`.
- Set the Bell modem's primary DNS to `192.168.2.211` once AdGuard answers
  public and internal queries; keep clients on automatic DNS.
- Keep required AdGuard settings in Ansible; UI changes are not backed up.

## Services VM Starting Blank

Only when deploying Ardougne **without** restoring the appdata archive. Do not
repeat these after a [restore](recovery.md#recover-a-fresh-services-vm).

- **qBittorrent:** set the permanent web UI username and password, set the
  download directory to `/media/downloads`, and enable localhost authentication
  bypass for the Gluetun port-forward hook ([Downloads](../services/downloads.md#qbittorrent)).
- **Radarr, Sonarr, Bazarr, Prowlarr:** configure indexers, download clients,
  and media roots.
- **Plex:** claim the server with `PLEX_CLAIM`, create libraries under `/media`,
  and set the custom server access URL ([Plex](../services/media.md#plex)). To
  keep an existing server, [migrate its data](../services/media.md#migrating-an-existing-plex-server)
  instead of claiming fresh.
- **Jellyfin:** complete the wizard, create users and libraries under `/media`,
  select NVIDIA NVENC, and set the transcode path to `/transcode`
  ([Jellyfin](../services/media.md#jellyfin)).
- **Seerr:** complete the wizard, choose the media server, and configure
  Radarr/Sonarr API keys, root folders, quality profiles, and permissions
  ([Seerr](../services/media.md#seerr)).
- **Tautulli:** complete the wizard and connect to `plex:32400`
  ([Tautulli](../services/media.md#tautulli)).
- **Uptime Kuma:** create the administrator, monitors, and Discord notification
  ([Monitoring](../services/monitoring.md#uptime-kuma)).
- **Homepage widgets:** copy the new API keys and tokens (Plex, Jellyfin,
  Seerr, Radarr, Sonarr, Tautulli, qBittorrent) into the `vault_homepage_*`
  variables and rerun `--tags monitoring`.
- Verify the Gluetun public IP, port forwarding, and namespace coupling.
- Run and verify an appdata backup.

## Secrets and External Accounts

- Keep the encrypted Vault and its password recoverable independently of the
  VMs and the controller.
- Create or rotate the Cloudflare API token with `Zone:Read` and `DNS:Edit` for
  `tuerolab.ca`.
- Create the Cloudflare Tunnel and its public hostnames, and store its token in
  the Vault ([Public Access](../services/reverse-proxy.md#public-access-cloudflare-tunnel)).
  The tunnel lives in Cloudflare, so a VM rebuild does not repeat this.
- Keep PIA, TrueNAS, AdGuard, GitHub SSH, Jupyter, and Homepage widget
  credentials in the [Vault](../ansible/vault.md).
