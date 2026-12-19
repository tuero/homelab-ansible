# Network Configuration

**Edit `group_vars/all/network.yml` when a host IP or network range changes.**
Ansible loads it for every host.

```yaml
homelab_ips:
  keldagrim: "192.168.2.110"
  gpu: "192.168.2.111"       # Varrock
  prifddinas: "192.168.2.210"
  infra: "192.168.2.211"     # Lumbridge
  services: "192.168.2.212"  # Ardougne / Caddy
  truenas: "192.168.2.234"   # Falador

homelab_lan_cidr: "192.168.2.0/24"
homelab_tailscale_cidr: "100.64.0.0/10"
homelab_admin_networks:
  - "{{ homelab_lan_cidr }}"
  - "{{ homelab_tailscale_cidr }}"

homelab_infra_previous_ip: "192.168.2.236"
```

## What References It

| Consumer | Example |
| --- | --- |
| Inventory connections | `ansible_host: "{{ homelab_ips.services }}"` |
| AdGuard listener and DNS rewrites | `answer: "{{ homelab_ips.services }}"` |
| Caddy upstreams | `upstream: "{{ homelab_ips.infra }}:3001"` |
| Caddy admin allowlist | `allowed_networks: "{{ homelab_admin_networks }}"` |
| TrueNAS mounts | `truenas_server: "{{ homelab_ips.truenas }}"` |
| Tailscale subnet route | `tailscale_advertise_routes: "{{ homelab_lan_cidr }}"` |
| Homepage | descriptions, widgets, and site monitors |

Update the map entry instead of editing these consumers.

## Changing an Address

1. Change the host or guest networking in Proxmox / Cloud-Init (and the
   hypervisor itself for a host). Ansible does not configure networking.
2. Update `homelab_ips` in `network.yml`.
3. When moving **Lumbridge**, set `homelab_infra_previous_ip` to its old
   address so the AdGuard role rewrites the persisted listener in
   `AdGuardHome.yaml` (a backup copy is kept). Set it to `""` when no migration
   is needed.
4. Apply the affected roles, typically:

    ```bash
    ./run.sh --limit infra_servers --tags adguard
    ./run.sh --limit services_servers --tags proxy,monitoring
    ```

5. Update the manual settings that reference addresses:
    - Bell modem primary DNS (Lumbridge's address)
    - Tailscale split-DNS nameserver for `tuerolab.ca`
    - IP-based application settings, such as Uptime Kuma monitors
    - The address tables in these docs and in the Obsidian notes
