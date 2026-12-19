# Services

Service-specific configuration, first-time setup, and validation. URLs and
ports are listed in the [Service Catalog](../architecture/inventory.md#service-catalog).

| Page | Host | Contents |
| --- | --- | --- |
| [Infra VM](infra.md) | Lumbridge | Tailscale, AdGuard Home |
| [GPU VM](gpu.md) | Varrock | Dev tools, CUDA, JupyterLab, project sync |
| [Docker](docker.md) | Ardougne | Layout, storage gate, Compose operations |
| [Media](media.md) | Ardougne | Plex, Jellyfin, Seerr, Plex Auto Languages, Tautulli, *arr apps, NVIDIA transcoding |
| [Downloads](downloads.md) | Ardougne | Gluetun and qBittorrent |
| [Monitoring](monitoring.md) | Ardougne | Homepage and Uptime Kuma |
| [Reverse Proxy](reverse-proxy.md) | Ardougne | Caddy, certificates, adding services |

## Compose Projects on Ardougne

| Project | Directory | Services |
| --- | --- | --- |
| `arr` | `/srv/docker/compose/arr` | `plex`, `jellyfin`, `seerr`, `plex-auto-languages`, `radarr`, `sonarr`, `tautulli`, `bazarr`, `prowlarr` |
| `downloads` | `/srv/docker/compose/downloads` | `gluetun`, `qbittorrent` |
| `reverse-proxy` | `/srv/docker/compose/reverse-proxy` | `caddy` |
| `monitoring` | `/srv/docker/compose/monitoring` | `homepage`, `uptime-kuma` |

Containers run as the `tuero` UID/GID, in the `America/Toronto` timezone, with
`restart: unless-stopped`. Containers that Caddy reaches by name join the
external Docker network `proxy`.
