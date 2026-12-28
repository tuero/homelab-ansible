# Inventory and Services

Addresses on this page come from `group_vars/all/network.yml`, the single
source of truth for homelab IPs. See [Network Configuration](../ansible/network.md)
before changing any of them.

## Network

| Item | Value |
| --- | --- |
| LAN | `192.168.2.0/24` |
| Gateway / modem | `192.168.2.1` (Bell) |
| Internal domain | `tuerolab.ca` |
| LAN DNS | AdGuard Home on Lumbridge at `192.168.2.211`, set as the Bell modem's primary DNS |
| Client DNS | Automatic (DHCP) through the modem |
| Remote DNS | Tailscale split DNS for `tuerolab.ca` through `192.168.2.211` |
| Tailscale range | `100.64.0.0/10` |

Static host and VM addresses are kept outside Bell's DHCP allocation range.
Caddy reaches non-Docker services by fixed IP, so it does not depend on guest
DNS.

## Systems and VMs

| System | Inventory name | DNS name | IP | VM ID | CPU | Memory | Purpose |
| --- | --- | --- | --- | --- | ---: | ---: | --- |
| Proxmox | – | `keldagrim.tuerolab.ca` | `192.168.2.110` | – | Intel Core i9-7960X (Skylake-X, 16C/32T) | 128 GiB DDR4 | GPU hypervisor; hosts Varrock |
| Proxmox | – | `prifddinas.tuerolab.ca` | `192.168.2.210` | – | Intel Core i9-10900K (10C/20T) | 32 GiB DDR4 | Infra/services hypervisor; hosts Lumbridge and Ardougne |
| TrueNAS | – | `falador.tuerolab.ca` | `192.168.2.234` | – | – | – | Storage |
| GPU VM | `gpu-server` | `varrock.tuerolab.ca` | `192.168.2.111` | `101` | 28 vCPU | 112 GiB | CUDA development and JupyterLab (RTX 3090) |
| Infra VM | `infra` | `lumbridge.tuerolab.ca` | `192.168.2.211` | `102` | 4 vCPU | 4 GiB | DNS, subnet routing, exit node; NIC MAC `02:24:11:3C:91:94` |
| Services VM | `services` | `ardougne.tuerolab.ca` | `192.168.2.212` | `103` | 8 vCPU | 16 GiB | Docker application services (GTX 1660) |

All VMs are full clones of Cloud-Init template `9000` on `local-lvm` with static
Cloud-Init addresses (gateway and initial DNS `192.168.2.1`). Cloud-Init creates
the user `tuero` and installs the controller's SSH key. See
[Proxmox › Create a VM](../infrastructure/proxmox.md#create-a-vm).

## Ansible Inventory

```text
gpu_servers:      gpu-server -> homelab_ips.gpu       (192.168.2.111)
infra_servers:    infra      -> homelab_ips.infra     (192.168.2.211)
services_servers: services   -> homelab_ips.services  (192.168.2.212)
```

All hosts connect as SSH user `tuero`.

## Service Catalog

| Service | Host | Preferred URL | Direct port | Deployment |
| --- | --- | --- | --- | --- |
| Proxmox admin | Keldagrim | `https://keldagrim.tuerolab.ca` | `8006/TCP` (recovery) | Caddy route |
| Proxmox admin | Prifddinas | `https://prifddinas.tuerolab.ca` | `8006/TCP` (recovery) | Caddy route |
| TrueNAS admin | Falador | `https://truenas.tuerolab.ca` | `81/TCP` (recovery) | Caddy route |
| JupyterLab | Varrock | `https://jupyter.tuerolab.ca` | `8888/TCP` | `jupyter` role + Caddy route |
| AdGuard Home DNS | Lumbridge | – | `53/TCP+UDP` | `adguard` role |
| AdGuard Home admin | Lumbridge | `https://adguard.tuerolab.ca` | `3001/TCP` | `adguard` role + Caddy route |
| Tailscale | Lumbridge | – | – | `tailscale` role + manual enrollment |
| Homepage | Ardougne | `https://homepage.tuerolab.ca` | Caddy only | `monitoring` project |
| Uptime Kuma | Ardougne | `https://status.tuerolab.ca` | Caddy only | `monitoring` project |
| Plex | Ardougne | `https://plex.tuerolab.ca/web` | `32400/TCP` | `arr` project; NVIDIA GPU |
| Jellyfin | Ardougne | `https://jellyfin.tuerolab.ca` | `8096/TCP` | `arr` project; NVIDIA GPU |
| Seerr | Ardougne | `https://seerr.tuerolab.ca` | `5055/TCP` | `arr` project |
| Plex Auto Languages | Ardougne | – (background) | none | `arr` project |
| Radarr | Ardougne | `https://radarr.tuerolab.ca` | `7878/TCP` | `arr` project |
| Sonarr | Ardougne | `https://sonarr.tuerolab.ca` | `8989/TCP` | `arr` project |
| Tautulli | Ardougne | `https://tautulli.tuerolab.ca` | `8181/TCP` | `arr` project |
| Bazarr | Ardougne | `https://bazarr.tuerolab.ca` | `6767/TCP` | `arr` project |
| Prowlarr | Ardougne | `https://prowlarr.tuerolab.ca` | `9696/TCP` | `arr` project |
| qBittorrent | Ardougne | `https://qbittorrent.tuerolab.ca` | `8080/TCP` via Gluetun | `downloads` project |
| Gluetun | Ardougne | – | qBittorrent's network namespace | `downloads` project |
| Caddy | Ardougne | routes above | `80/TCP`, `443/TCP+UDP` | `reverse-proxy` project |
| cloudflared | Ardougne | – (background) | none | `reverse-proxy` project; Cloudflare Tunnel |

Direct Docker ports are published on Ardougne and are not restricted by a host
firewall from this repository. Prefer the HTTPS names for normal access.

## DNS Rewrites

`adguardhome_dns_rewrites` in `group_vars/infra_servers/vars.yml` maps:

```text
falador.tuerolab.ca     -> 192.168.2.234   (TrueNAS, direct)
keldagrim.tuerolab.ca   -> 192.168.2.212   (Caddy -> 192.168.2.110:8006)
prifddinas.tuerolab.ca  -> 192.168.2.212   (Caddy -> 192.168.2.210:8006)
varrock.tuerolab.ca     -> 192.168.2.111
lumbridge.tuerolab.ca   -> 192.168.2.211
ardougne.tuerolab.ca    -> 192.168.2.212
truenas.tuerolab.ca     -> 192.168.2.212
homepage.tuerolab.ca    -> 192.168.2.212
status.tuerolab.ca      -> 192.168.2.212
jupyter.tuerolab.ca     -> 192.168.2.212
adguard.tuerolab.ca     -> 192.168.2.212
radarr.tuerolab.ca      -> 192.168.2.212
sonarr.tuerolab.ca      -> 192.168.2.212
tautulli.tuerolab.ca    -> 192.168.2.212
plex.tuerolab.ca        -> 192.168.2.212
jellyfin.tuerolab.ca    -> 192.168.2.212
seerr.tuerolab.ca       -> 192.168.2.212
bazarr.tuerolab.ca      -> 192.168.2.212
prowlarr.tuerolab.ca    -> 192.168.2.212
qbittorrent.tuerolab.ca -> 192.168.2.212
```

Both Proxmox names resolve to Ardougne, where Caddy forwards to the hypervisor.
For direct recovery access use `https://192.168.2.110:8006` or
`https://192.168.2.210:8006`.

## Storage Mounts

| Guest | TrueNAS share | Mount point | Purpose |
| --- | --- | --- | --- |
| Varrock | `backup` | `/mnt/backup` | GPU server backup/storage |
| Varrock | `projects` | `/mnt/projects` | Canonical project source trees (`mfsymlinks`) |
| Ardougne | `media` | `/mnt/media` | Downloads and media library |
| Ardougne | `service-backups` | `/mnt/service-backups` | Services appdata archive (root-only) |

Shares are mounted over SMB/CIFS `3.1.1` with credentials in
`/etc/samba/credentials/truenas` (mode `0600`) and the options
`_netdev,nofail,x-systemd.automount`.

The `media` share is laid out as:

```text
media/
├── downloads/
├── Movies/
├── Anime/
├── Anime Movies/
├── TV Shows/
└── Sports/
```
