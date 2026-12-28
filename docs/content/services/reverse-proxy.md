# Reverse Proxy (`reverse-proxy` project)

Caddy runs on Ardougne in `/srv/docker/compose/reverse-proxy`, listening on
`80/TCP` and `443/TCP+UDP`. It is built locally (`tuerolab-caddy:<version>-cloudflare`)
from `caddy:<caddy_version>-builder` with `xcaddy` and the pinned
`caddy-dns/cloudflare` module.

```bash
./run.sh --limit services_servers --tags proxy
docker compose --project-directory /srv/docker/compose/reverse-proxy ps
```

- **Certificates:** ACME DNS-01 through Cloudflare using
  `vault_cloudflare_api_token` (`Zone:Read`, `DNS:Edit` for `tuerolab.ca`),
  rendered into `cloudflare.env`. See
  [Routing › HTTPS and Certificates](../architecture/routing.md#https-and-certificates).
- **State:** certificates and runtime data in `/srv/docker/appdata/caddy`
  (`data/`, `config/`), included in backups.
- **Admin API:** `0.0.0.0:2019` inside the container, reachable only on the
  `proxy` network (used by the Homepage widget).
- **Upstreams:** Docker service names on the `proxy` network, fixed LAN IPs for
  other machines, and `host.docker.internal` for qBittorrent.

Routes are generated from `reverse_proxy_routes` in
`roles/reverse_proxy/defaults/main.yml`. Each route can set:

| Key | Effect |
| --- | --- |
| `host` | Hostname Caddy serves |
| `upstream` | Target (`name:port`, `ip:port`, or `https://ip:port`) |
| `allowed_networks` | Only these source CIDRs are proxied; others get `403 Forbidden` |
| `tls_insecure_skip_verify` | Skip upstream certificate checks (Proxmox self-signed certs) |

Caddy is recreated whenever the `Caddyfile` changes. This is deliberate: the
file is a single-file bind mount and Ansible replaces templates atomically, so a
reload alone could keep reading the old inode. The image is rebuilt only when
the Dockerfile changes.

## Public Access (Cloudflare Tunnel)

`cloudflared` runs in the same Compose project and connects outbound to
Cloudflare, so public access needs no port forwarding. It is stateless: the
tunnel, its hostnames, and their DNS records live in Cloudflare, and
`vault_cloudflare_tunnel_token` (rendered into `cloudflared.env`) reconnects a
rebuilt VM to the same tunnel.

| Public hostname | Tunnel service |
| --- | --- |
| `seerr.tuerolab.ca` | `http://seerr:5055` |

### Publishing another service

| Service | Ansible change | Cloudflare change |
| --- | --- | --- |
| Already in this repo and on the `proxy` network | None | Add a route |
| New service | [Add it](#adding-an-http-service) and deploy first | Add a route |

The tunnel token and the `cloudflared` container stay the same in both cases.

1. Confirm that the service has its own strong login and that open sign-up is off.
2. In the Cloudflare dashboard, open the existing tunnel and add a
   **Published application** route:

    | Field | Value |
    | --- | --- |
    | Subdomain / domain | `name` / `tuerolab.ca` |
    | Path | blank |
    | Service | `http://<container>:<port>`, using the container's internal port |

    For a service outside Docker, use its LAN address, such as
    `http://192.168.2.111:8888`.

3. Check that Cloudflare created a proxied `name` CNAME in the zone's DNS records.
4. Test `https://name.tuerolab.ca` over cellular with Tailscale off. A `502`
   usually means `cloudflared` cannot reach the service: check the name, port,
   and `proxy` network.
5. Add the hostname to the table above.

Keep the AdGuard rewrite and Caddy route: LAN and Tailscale clients still use
them. To stop publishing a service, delete its tunnel route and its CNAME if
that remains.

!!! warning
    Tunnel traffic goes straight to the container and bypasses Caddy, including
    `allowed_networks`. Publish only services with their own strong login. Do
    not forward port `443` to Caddy instead: most routes have no
    `allowed_networks` and would become public.

If the token is rotated, update the Vault and rerun `--tags proxy`. To check the
connection:

```bash
ssh tuero@192.168.2.212 docker logs --tail 20 cloudflared
```

## Adding an HTTP Service

For a service exposed as `name.tuerolab.ca`:

1. Add its container and appdata directory to the appropriate role.
2. Attach it to the external `proxy` network if Caddy should address it by name.
3. Add `name.tuerolab.ca → {{ homelab_ips.services }}` to
   `adguardhome_dns_rewrites` in `group_vars/infra_servers/vars.yml`.
4. Add a route to `reverse_proxy_routes`: a Docker service name and port for
   containers, or `{{ homelab_ips.<host> }}:<port>` for services outside Docker.
   Add `allowed_networks: "{{ homelab_admin_networks }}"` for admin interfaces.
5. If it is stateful, add its Compose project to
   `service_backup_compose_projects` and its appdata directory to **both**
   `service_backup_expected_directories` and
   `service_restore_expected_directories`.
6. If it uses `/mnt/media`, list it in the
   [storage gate table](docker.md#storage-readiness-gate).
7. Add it to Homepage (`services.yaml.j2`) if wanted.
8. Deploy:

    ```bash
    ./run.sh --limit infra_servers --tags adguard
    ./run.sh --limit services_servers --tags <role>,proxy,monitoring,backups
    ```

9. Verify DNS, HTTPS, and backup coverage:

    ```bash
    dig @192.168.2.211 name.tuerolab.ca +short
    curl --fail --head https://name.tuerolab.ca
    ssh tuero@192.168.2.212 sudo systemctl start service-appdata-backup.service
    ```

10. Record the service in the [Service Catalog](../architecture/inventory.md#service-catalog).
11. The service is now available on the LAN and Tailscale only. To make it
    public, also follow [Publishing another service](#publishing-another-service).
