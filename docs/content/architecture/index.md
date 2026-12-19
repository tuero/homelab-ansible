# Architecture

The homelab runs on two Proxmox hypervisors and one TrueNAS system on a single
`192.168.2.0/24` LAN behind a Bell modem.

- **Keldagrim** is dedicated to **Varrock**, the GPU development VM, which has
  an NVIDIA RTX 3090 passed through.
- **Prifddinas** hosts **Lumbridge** (DNS and remote access) and **Ardougne**
  (all Docker services), which has an NVIDIA GTX 1660 passed through for media
  transcoding.
- **Falador** (TrueNAS) provides SMB shares for media, backups, projects, and
  Proxmox storage.

Naming follows a simple pattern: each hypervisor sits at an `x10` address and
its VMs follow it (`.110` → `.111`; `.210` → `.211`, `.212`).

## Pages

- [Inventory and Services](inventory.md): systems, VMs, IP addresses, DNS
  names, ports, service catalog, and storage mounts.
- [Routing and Access](routing.md): how DNS, Caddy, and Tailscale get a request
  from a browser to a service.

## Responsibilities

```mermaid
flowchart TB
    internet((Internet))
    tailnet((Tailscale<br/>tailnet))
    subgraph lan["LAN 192.168.2.0/24"]
        modem["Bell modem<br/>192.168.2.1"]
        lumbridge["Lumbridge 192.168.2.211<br/>AdGuard Home · Tailscale router / exit node"]
        ardougne["Ardougne 192.168.2.212<br/>Caddy :80/:443 · Docker services"]
        varrock["Varrock 192.168.2.111<br/>JupyterLab :8888 · CUDA"]
        falador["Falador 192.168.2.234<br/>TrueNAS :81"]
        pve["Keldagrim .110 / Prifddinas .210<br/>Proxmox :8006"]
    end
    internet --- modem
    tailnet --- lumbridge
    modem -- "DNS" --> lumbridge
    ardougne -- "proxies" --> varrock
    ardougne -- "proxies" --> falador
    ardougne -- "proxies" --> lumbridge
    ardougne -- "proxies" --> pve
```
