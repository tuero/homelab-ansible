# Monitoring (`monitoring` project)

The `monitoring` Compose project at `/srv/docker/compose/monitoring` runs
Homepage and Uptime Kuma. Caddy restricts both to LAN (`192.168.2.0/24`) and
Tailscale (`100.64.0.0/10`) sources:

```text
https://homepage.tuerolab.ca
https://status.tuerolab.ca
```

Deploy DNS, routes, and the stack:

```bash
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags storage,proxy,monitoring,backups
```

## Homepage

Homepage configuration is rendered by Ansible into
`/srv/docker/appdata/homepage` (`settings.yaml`, `services.yaml`,
`bookmarks.yaml`, `custom.css`, and local icons). Edit the role templates, not
those files; Homepage is recreated when they change.

| Section | Contents |
| --- | --- |
| Documentation | Homelab Wiki: a link to this documentation site |
| Systems | Keldagrim, Prifddinas, Varrock, Lumbridge, Ardougne, Falador, with their IPs and links |
| Monitoring | Uptime Kuma (status widget), Caddy (admin API widget) |
| Infrastructure | Proxmox ×2, TrueNAS, AdGuard Home (widgets), JupyterLab |
| Media | Plex, Jellyfin, Seerr, Radarr, Sonarr, Tautulli, qBittorrent (widgets); Bazarr, Prowlarr, Gluetun |

Services have `siteMonitor` HTTP reachability checks against internal
addresses. The widgets authenticate with the `vault_homepage_*` variables (see
[Vault](../ansible/vault.md)):

- **Proxmox** widgets use the API token `api@pam!homepage` on each hypervisor.
- **TrueNAS** uses the `root` account (SCALE, API v1).
- **AdGuard** uses `tuero` / `vault_adguard_password`.
- **Caddy** reads its admin API at `http://caddy:2019` over the `proxy` network
  (not published on the host).

Homepage intentionally has **no Docker socket or Docker API access**, so a
compromised dashboard cannot read container environment variables or data.

## Uptime Kuma

Uptime Kuma stores its administrator account, monitors, notifications, status
pages, and history in `/srv/docker/appdata/uptime-kuma` (owned by `tuero`,
mode `0700`), which is in the appdata archive.

On a blank deployment:

1. Open `https://status.tuerolab.ca` and create the administrator account.
2. Add HTTP(s) monitors:

    ```text
    http://radarr:7878
    http://sonarr:8989
    http://tautulli:8181
    http://plex:32400/identity
    http://jellyfin:8096/health
    http://seerr:5055/api/v1/status
    http://bazarr:6767
    http://prowlarr:9696
    http://host.docker.internal:8080
    http://192.168.2.211:3001
    http://192.168.2.111:8888
    ```

    The service names resolve because Uptime Kuma shares the `proxy` network.
    `host.docker.internal:8080` reaches qBittorrent through Gluetun's published
    port; the last two monitor AdGuard and JupyterLab on their VMs.

3. In **Settings › Notifications**, add Pushover and Discord notifications, test
   them, and attach them to the monitors. Their keys and webhook live in appdata;
   treat them as secrets.
4. Tune intervals, accepted status codes, and thresholds. For endpoints that
   redirect, accept the appropriate `3xx` or monitor a direct endpoint.

To be warned when certificate renewal fails, add an HTTP(s) monitor for
`https://seerr.tuerolab.ca/api/v1/status` and turn on **Certificate Expiry
Notification**. Caddy normally renews about a month before expiry, so an alert at
21 days means renewal is failing. One monitor is enough to catch a bad Cloudflare
token, because every certificate uses the same one. Uptime Kuma can reach this
name only because `uptime_kuma_certificate_host` adds it to the container.

A push monitor also reports nightly backup results; see
[Failure alerts](../operations/backups.md#failure-alerts).

The Homepage Uptime Kuma widget reads the status page with slug `default`.

After a restore, open both apps to confirm their state. A restored Uptime Kuma
keeps its account, monitors, notifications, and history.
