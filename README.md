# Homelab Ansible

Ansible configuration for the `tuerolab.ca` homelab: Ubuntu VMs on Proxmox,
backed by TrueNAS storage.

| Group | Host | IP | Role |
| --- | --- | --- | --- |
| `gpu_servers` | Varrock (`gpu-server`) | `192.168.2.111` | CUDA development and JupyterLab |
| `infra_servers` | Lumbridge (`infra`) | `192.168.2.211` | AdGuard Home DNS, Tailscale |
| `services_servers` | Ardougne (`services`) | `192.168.2.212` | Docker services (Caddy, media, downloads, monitoring) |

Proxmox, Cloud-Init, TrueNAS shares, static addressing, and GPU passthrough are
prerequisites; this repository configures the VMs from there.

## Documentation

Full documentation lives at **<https://tuero.github.io/homelab-ansible/>**,
built from [`docs/`](docs/) with [Zensical](https://zensical.org/). Preview it
locally with:

```bash
cd docs && uvx zensical serve
```

## Quick Start

```bash
ansible-vault edit group_vars/all/vault.yml   # secrets
./run.sh                                      # whole homelab
./run.sh --limit services_servers --tags arr  # one role on one host group
```

Host addresses are defined once in `group_vars/all/network.yml`.
