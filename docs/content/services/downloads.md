# Downloads (`downloads` project)

The `downloads` Compose project at `/srv/docker/compose/downloads` runs Gluetun
and qBittorrent. qBittorrent shares Gluetun's network namespace
(`network_mode: service:gluetun`), so all of its traffic goes through the VPN.

```bash
./run.sh --limit services_servers --tags downloads
docker compose --project-directory /srv/docker/compose/downloads ps
```

## Gluetun

| Setting | Value |
| --- | --- |
| Provider | Private Internet Access, OpenVPN over UDP |
| Credentials | `vault_pia_username` / `vault_pia_password` → `pia.env` (mode `0600`) |
| Regions | `CA Toronto`, `CA Ontario`, `CA Montreal` |
| Port forwarding | On; only port-forwarding servers are used |
| Firewall input | `8080` (qBittorrent web UI) |
| Server list refresh | Every 12 h; must stay under 24 h, because the nightly backup restarts the timer |
| State | `/srv/docker/appdata/gluetun` |

Gluetun publishes host port `8080` for qBittorrent's web UI. Caddy reaches it
at `host.docker.internal:8080` for `https://qbittorrent.tuerolab.ca`.

When PIA assigns a forwarded port, Gluetun's up-command posts it to
qBittorrent's local API (`setPreferences`) as the listening port on the VPN
interface; the down-command resets it. **This depends on qBittorrent allowing
unauthenticated API requests from localhost.**

## qBittorrent

The LinuxServer image runs as `tuero` with state in
`/srv/docker/appdata/qbittorrent` and `/mnt/media` at `/media`.

On blank appdata, find the temporary `admin` password:

```bash
docker compose --project-directory /srv/docker/compose/downloads \
  logs qbittorrent | grep -i -A3 -B3 password
```

Then, in the web UI:

- Set a permanent username (`tuero`) and password. Homepage's widget uses
  `vault_homepage_qbittorrent_password`.
- Set the download directory to `/media/downloads`.
- Enable **Bypass authentication for clients on localhost** so the port-forward
  hook works.

## Verification

Gluetun and the host must use different public IPs:

```bash
docker exec gluetun wget -qO- https://ipinfo.io/ip
curl https://ipinfo.io/ip
```

The forwarded port and qBittorrent's listening port must match:

```bash
docker logs gluetun 2>&1 | grep -i -E 'port forward|forwarded port'
docker exec gluetun wget -qO- \
  http://127.0.0.1:8080/api/v2/app/preferences \
  | tr ',' '\n' | grep '"listen_port"'
```

Check both again after a VPN reconnect.

Namespace coupling check:

```bash
docker run --rm --network container:gluetun curlimages/curl -s https://ipinfo.io/ip
docker compose --project-directory /srv/docker/compose/downloads stop gluetun
docker run --rm --network container:gluetun curlimages/curl \
  --max-time 10 https://ipinfo.io/ip
docker compose --project-directory /srv/docker/compose/downloads up -d
```

The second request should fail because Gluetun's namespace is gone. This
confirms the coupling but is not a complete leak test; also confirm qBittorrent
still uses `network_mode: service:gluetun` and publishes no ports of its own.
