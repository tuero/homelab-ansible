# Infra VM (Lumbridge)

Lumbridge (`192.168.2.211`) runs AdGuard Home and Tailscale directly on the
host, not in Docker. It has no VM-local state that needs backing up while
AdGuard configuration stays Ansible-managed; see
[Recover a Fresh Infra VM](../operations/recovery.md#recover-a-fresh-infra-vm).

```bash
./run.sh --limit infra_servers
```

## Tailscale

The `tailscale` role installs the current Tailscale package, enables IPv4 and
IPv6 forwarding, and — once the node is authenticated — runs:

```text
tailscale set --advertise-routes=192.168.2.0/24 --advertise-exit-node=true
tailscale set --auto-update=true
```

Tailscale is deliberately not pinned: it updates itself, which can briefly
interrupt remote access.

First-time enrollment and admin-console approval are manual:

```bash
./run.sh --limit infra_servers
ssh tuero@192.168.2.211
sudo tailscale up          # open the URL it prints and authenticate
tailscale status
```

Then rerun the role so it applies the advertisements:

```bash
./run.sh --limit infra_servers --tags tailscale
```

In the Tailscale admin console:

- Approve the subnet route `192.168.2.0/24` and exit-node use.
- Disable key expiry for Lumbridge. Otherwise remote access stops when the key
  expires, until someone signs in again on the machine.
- Configure split DNS: a custom nameserver `192.168.2.211`,
  **Restrict to search domain** `tuerolab.ca`, with **Use with exit node**
  enabled.
- Keep MagicDNS enabled.

## AdGuard Home

The `adguard` role:

- Installs the pinned `adguardhome_version` release into `/opt/AdGuardHome` and
  registers the `AdGuardHome` systemd service.
- On first run, completes the setup wizard through its API: binds DNS (`53`)
  and the admin UI (`3001`) to `192.168.2.211` and creates admin user `tuero`
  with `vault_adguard_password`.
- Migrates the persisted listener address from `homelab_infra_previous_ip` when
  it is set (see [Network Configuration](../ansible/network.md#changing-an-address)).
- Sends `adguardhome_dns_rewrites` to AdGuard's `set_rules` API as
  `||<domain>^$dnsrewrite=NOERROR;A;<ip>` rules.
- Sets the DNS rate limit to `adguardhome_ratelimit` (`0`, off). AdGuard's
  default of 20 lookups a second is shared by the whole LAN, so busy pages would
  lose queries. Keep DNS unreachable from the internet while it is off.

!!! warning "Custom filtering rules are Ansible-owned"
    `set_rules` replaces the entire custom rule list. A role run removes any
    custom rules added by hand in the UI. Put required rules in Ansible.
    Other UI settings (upstream resolvers, client groups, blocklists) survive
    role runs but are not backed up or recreated on a fresh VM.

The admin UI is at `https://adguard.tuerolab.ca` through Caddy, with direct
access at `http://192.168.2.211:3001`.

```bash
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags proxy
```

Verify DNS and the HTTPS route:

```bash
dig @192.168.2.211 varrock.tuerolab.ca +short
dig @192.168.2.211 lumbridge.tuerolab.ca +short
dig @192.168.2.211 ardougne.tuerolab.ca +short
dig @192.168.2.211 falador.tuerolab.ca +short
dig @192.168.2.211 adguard.tuerolab.ca +short
dig @192.168.2.211 example.com +short     # public resolution
curl --fail --head https://adguard.tuerolab.ca
```

The Bell modem uses `192.168.2.211` as its primary DNS. After rebuilding
Lumbridge, only point the modem at it once the public and internal queries
above succeed.
