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
