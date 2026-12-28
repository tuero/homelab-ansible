# Routing and Access

This page explains how names resolve and how requests reach services. See
[Inventory and Services](inventory.md) for the authoritative addresses and
ports.

## Components

```text
LAN: 192.168.2.0/24

                         Tailscale tailnet
                                |
                                v
                    Lumbridge / Infra VM
                    192.168.2.211
                    - Tailscale subnet router
                    - Tailscale exit node
                    - AdGuard Home DNS
                         |
                         | DNS rewrites
                         v
  +----------------------+-----------------------+
  |                      |                       |
  v                      v                       v
Falador               Varrock                Ardougne
TrueNAS               GPU VM                 Services VM
192.168.2.234         192.168.2.111          192.168.2.212
                      Jupyter :8888          Caddy :80/:443
                                             Docker services
```

AdGuard answers internal `tuerolab.ca` names. Caddy terminates HTTPS on
Ardougne and either proxies to a Docker container or reaches a service on
another machine by its fixed LAN IP.

## DNS

AdGuard listens on `192.168.2.211:53` and holds rewrites for each host and every
Caddy-backed service name.

The Bell modem uses `192.168.2.211` as its primary DNS, and clients use
automatic DHCP DNS. Depending on which DNS setting Bell exposes, the modem
either advertises AdGuard to clients or forwards their queries itself. Guests
that use the modem (`192.168.2.1`) as DNS rely on that forwarding; check it with:

```bash
dig @192.168.2.1 ardougne.tuerolab.ca +short
```

| Client | Name resolution | Preferred access |
| --- | --- | --- |
| LAN device | Automatic DHCP DNS through the modem → AdGuard | HTTPS names such as `https://radarr.tuerolab.ca` |
| Homelab VM | Do not assume AdGuard DNS | Fixed IP and direct port for cross-VM calls |
| Tailscale client | Split DNS sends `tuerolab.ca` queries to AdGuard | HTTPS names, with the subnet route accepted |

!!! warning "Changing DNS on the modem"
    Before pointing the modem at AdGuard (for example after rebuilding
    Lumbridge), confirm that both a public and an internal query succeed
    directly against `192.168.2.211`. Leave the modem on automatic DNS until
    then so Internet DNS does not depend on a VM that is not ready.

## LAN Browser Flow

```mermaid
sequenceDiagram
    participant B as Browser
    participant A as AdGuard<br/>192.168.2.211
    participant C as Caddy<br/>192.168.2.212:443
    participant S as radarr:7878
    B->>A: DNS query radarr.tuerolab.ca
    A-->>B: A 192.168.2.212 (rewrite)
    B->>C: HTTPS, SNI radarr.tuerolab.ca
    C->>S: reverse_proxy over Docker "proxy" network
    S-->>C: response
    C-->>B: response
```

Caddy's upstreams:

```text
Caddy (Ardougne)
  +--> radarr:7878                 Docker proxy network
  +--> sonarr:8989                 Docker proxy network
  +--> tautulli:8181               Docker proxy network
  +--> plex:32400                  Docker proxy network
  +--> jellyfin:8096               Docker proxy network
  +--> seerr:5055                  Docker proxy network
  +--> bazarr:6767                 Docker proxy network
  +--> prowlarr:9696               Docker proxy network
  +--> homepage:3000               Docker proxy network   (LAN/Tailscale only)
  +--> uptime-kuma:3001            Docker proxy network   (LAN/Tailscale only)
  +--> host.docker.internal:8080   qBittorrent through Gluetun
  +--> 192.168.2.211:3001          AdGuard Home
  +--> 192.168.2.111:8888          JupyterLab
  +--> 192.168.2.234:81            TrueNAS                (LAN/Tailscale only)
  +--> https://192.168.2.110:8006  Keldagrim Proxmox      (LAN/Tailscale only)
  `--> https://192.168.2.210:8006  Prifddinas Proxmox     (LAN/Tailscale only)
```

The browser sees one HTTPS endpoint, `192.168.2.212:443`, even when the
upstream runs on Lumbridge, Varrock, Falador, or a hypervisor.

Routes marked *LAN/Tailscale only* carry `allowed_networks` and return
`403 Forbidden` to any source outside `192.168.2.0/24` and `100.64.0.0/10`.
The Proxmox routes skip upstream TLS verification because the hypervisors use
self-signed certificates.

## How One IP Selects Different Services

DNS chooses an IP address only. It does not choose an application port or a
Docker service.

```text
https://radarr.tuerolab.ca
  | DNS answer:         192.168.2.212
  | TCP/TLS connection: 192.168.2.212:443
  | TLS hostname (SNI): radarr.tuerolab.ca
  | HTTP Host header:   radarr.tuerolab.ca
  v
Caddy route: radarr.tuerolab.ca -> radarr:7878

https://sonarr.tuerolab.ca
  | DNS answer:         192.168.2.212
  | TCP/TLS connection: 192.168.2.212:443
  | TLS hostname (SNI): sonarr.tuerolab.ca
  | HTTP Host header:   sonarr.tuerolab.ca
  v
Caddy route: sonarr.tuerolab.ca -> sonarr:8989
```

This is name-based virtual hosting: many HTTPS names share Caddy's one IP and
port `443`, and Caddy uses the requested hostname to choose the certificate and
upstream.

Direct application ports bypass Caddy and need the port in the URL:

```text
http://192.168.2.212:7878        -> Radarr
http://192.168.2.212:8989        -> Sonarr
http://192.168.2.212:8181        -> Tautulli
http://192.168.2.212:32400/web   -> Plex
http://192.168.2.212:8096        -> Jellyfin
http://192.168.2.212:5055        -> Seerr
http://192.168.2.212:6767        -> Bazarr
http://192.168.2.212:9696        -> Prowlarr
http://192.168.2.212:8080        -> qBittorrent
http://192.168.2.211:3001        -> AdGuard Home
http://192.168.2.111:8888        -> JupyterLab
```

Plex advertises its proxied address to clients through **Settings › Network ›
Custom server access URLs** set to `https://plex.tuerolab.ca:443`. Jellyfin
publishes `https://jellyfin.tuerolab.ca` through `JELLYFIN_PublishedServerUrl`.

## VM-to-VM Flow

Cross-VM calls use fixed IPs and direct ports. Caddy does not need guest DNS
for its cross-VM routes because those upstreams are IP addresses.

```text
Ardougne Caddy / Homepage / Uptime Kuma
  +--> 192.168.2.211:3001  AdGuard Home
  `--> 192.168.2.111:8888  JupyterLab
```

Direct ports are also the recovery path when DNS or Caddy is unavailable.

## Remote Tailscale Flow

Lumbridge advertises `192.168.2.0/24` as a subnet route. A Tailscale device must
accept that route to reach the LAN addresses AdGuard returns.

```mermaid
sequenceDiagram
    participant R as Remote Tailscale device
    participant A as AdGuard on Lumbridge
    participant L as Lumbridge subnet router
    participant C as Caddy on Ardougne
    R->>A: split-DNS query *.tuerolab.ca
    A-->>R: 192.168.2.212
    R->>L: HTTPS to 192.168.2.212 via subnet route
    L->>C: forwarded onto the LAN
    C-->>R: requested service
```

Selecting Lumbridge as an exit node sends general Internet traffic through it.
Split DNS lets `tuerolab.ca` names work remotely without the exit node, as long
as the subnet route is approved and active.

## Public Internet Flow

Only hostnames published on the Cloudflare Tunnel are reachable without the LAN
or Tailscale. Currently that is `seerr.tuerolab.ca`.

```text
Internet client -> Cloudflare edge (HTTPS) -> tunnel -> cloudflared -> seerr:5055
```

`cloudflared` on Ardougne makes outbound connections only, so the modem forwards
no ports. This path bypasses Caddy, while LAN and Tailscale clients still get
`192.168.2.212` from AdGuard and use Caddy. See
[Reverse Proxy › Public Access](../services/reverse-proxy.md#public-access-cloudflare-tunnel).

## HTTPS and Certificates

Caddy uses Cloudflare DNS-01 validation to obtain Let's Encrypt certificates, so
no inbound port forwarding is needed for issuance.

```text
Caddy on Ardougne
  | Cloudflare API token (Ansible Vault -> cloudflare.env)
  v
Cloudflare DNS API creates a temporary ACME TXT record
  v
Let's Encrypt validates DNS and issues the certificate
```

The token needs `Zone:Read` and `DNS:Edit` for `tuerolab.ca`. It is rendered
into `/srv/docker/compose/reverse-proxy/cloudflare.env` by Ansible and is not
part of the appdata backup.

## Adding a Caddy-Backed Service

See [Reverse Proxy › Adding an HTTP Service](../services/reverse-proxy.md#adding-an-http-service).
