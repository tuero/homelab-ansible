# Tuerolab Homelab

This site documents the `tuerolab.ca` homelab: what runs where, how it is
reproduced, and what still has to be done by hand. The
[homelab-ansible](https://github.com/tuero/homelab-ansible) repository is the
source of truth for guest configuration, addresses, service versions, and
routes. When this site and the repository disagree, the repository wins.

## At a Glance

| System | Role | Address |
| --- | --- | --- |
| **Keldagrim** | Proxmox host for the GPU VM | `192.168.2.110` |
| **Prifddinas** | Proxmox host for the infra and services VMs | `192.168.2.210` |
| **Varrock** (`gpu-server`) | CUDA development and JupyterLab | `192.168.2.111` |
| **Lumbridge** (`infra`) | AdGuard Home DNS, Tailscale subnet router and exit node | `192.168.2.211` |
| **Ardougne** (`services`) | Docker: Caddy, media, downloads, monitoring | `192.168.2.212` |
| **Falador** | TrueNAS storage | `192.168.2.234` |

```mermaid
flowchart LR
    subgraph keldagrim["Keldagrim · Proxmox"]
        varrock["Varrock<br/>GPU VM"]
    end
    subgraph prifddinas["Prifddinas · Proxmox"]
        lumbridge["Lumbridge<br/>Infra VM"]
        ardougne["Ardougne<br/>Services VM"]
    end
    falador[("Falador<br/>TrueNAS")]
    varrock -- "SMB: backup, projects" --> falador
    ardougne -- "SMB: media, service-backups" --> falador
    keldagrim -- "pve-compute" --> falador
    prifddinas -- "pve-compute" --> falador
```

## How the Lab Is Reproduced

The reproducible path has three layers:

```text
Proxmox and TrueNAS prerequisites
    -> create or restore reachable Ubuntu VMs (Cloud-Init)
    -> run Ansible to configure the guests
    -> restore service appdata when recovering application state
```

`./run.sh` configures VMs that already exist. It does **not** create Proxmox
VMs, configure host PCI passthrough, create TrueNAS datasets, or restore
service appdata unless explicitly asked to.

## Where to Start

<div class="grid cards" markdown>

- :material-sitemap: **[Architecture](architecture/index.md)**

    Systems, IP addresses, service catalog, DNS, and request routing.

- :material-server: **[Infrastructure](infrastructure/index.md)**

    Proxmox hosts, Cloud-Init templates, GPU passthrough, and TrueNAS shares.

- :material-ansible: **[Ansible](ansible/index.md)**

    Controller setup, Vault, provisioning, network variables, and version pins.

- :material-docker: **[Services](services/index.md)**

    Per-service configuration, setup, and validation.

- :material-backup-restore: **[Operations](operations/index.md)**

    Backups, recovery runbooks, and manual steps.

</div>

## Quick Commands

All commands run on the Mac controller from `~/Documents/homelab-ansible`.

```bash
./run.sh                                  # whole homelab
./run.sh --limit gpu_servers              # Varrock
./run.sh --limit infra_servers            # Lumbridge
./run.sh --limit services_servers         # Ardougne
./run.sh --limit services_servers --tags arr   # one role on one host group
```
