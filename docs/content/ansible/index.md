# Ansible

The repository configures Ubuntu VMs that already exist in Proxmox. Proxmox,
Cloud-Init, TrueNAS datasets and shares, static addressing, and GPU PCI
passthrough are external prerequisites (see [Infrastructure](../infrastructure/index.md)).

- Local checkout: `~/Documents/homelab-ansible` on the Mac controller
- Remote: <https://github.com/tuero/homelab-ansible>

## Controller Setup

Install Ansible on the controller:

=== "macOS"

    ```bash
    brew install ansible
    ```

=== "Ubuntu / WSL"

    ```bash
    sudo apt update
    sudo apt install -y ansible
    ```

`run.sh` installs the Galaxy collections in `requirements.yml`
(`ansible.posix`, `community.docker`), checks that the Vault exists, and runs
`site.yml --ask-vault-pass` with any extra arguments you pass.

### Prerequisites

- The controller reaches `192.168.2.111`, `192.168.2.211`, and `192.168.2.212`
  over SSH.
- Cloud-Init created user `tuero` and installed the controller's SSH key.
- `group_vars/all/network.yml` matches the real addresses.
- TrueNAS and the required shares exist.
- GPU passthrough is attached to Varrock and Ardougne.
- `group_vars/all/vault.yml` exists and is encrypted ([Vault](vault.md)).

## Repository Layout

```text
ansible.cfg                  inventory path, pipelining, no retry files
site.yml                     all plays and role order
run.sh                       entry point (Galaxy collections + --ask-vault-pass)
image-pin.sh                 resolve a LinuxServer image tag and digest
inventory/hosts.yml          three host groups, addresses from network.yml
group_vars/all/network.yml   homelab_ips map, LAN/Tailscale CIDRs
group_vars/all/vars.yml      user, timezone, packages, SSH keys, TrueNAS defaults
group_vars/all/vault.yml     encrypted secrets
group_vars/gpu_servers/      dev packages, LLVM/GCC/CUDA/Jupyter pins, mounts
group_vars/infra_servers/    Tailscale routes, AdGuard listener and DNS rewrites
group_vars/services_servers/ mounts, NVIDIA toggle, Docker storage gate
roles/                       one role per concern (below)
```

## Plays and Role Order

```text
All VMs:      common

GPU VM:       dev_tools -> truenas_mounts -> project_sync -> github_ssh
              -> nvidia_cuda -> unattended_updates -> jupyter -> post_install

Infra VM:     tailscale -> adguard

Services VM:  truenas_mounts -> service_appdata_restore (recovery only)
              -> docker -> nvidia_container -> arr_stack -> downloads_stack
              -> reverse_proxy -> monitoring_stack -> service_backups
              -> unattended_updates
```

## Roles and Tags

| Role | Host group | Tags | What it does |
| --- | --- | --- | --- |
| `common` | all | `common` | Asserts Ubuntu, dist-upgrades, sets `America/Toronto`, installs base packages and `qemu-guest-agent`, manages X11 forwarding and extra SSH keys, reboots if required or if the NVIDIA driver versions differ |
| `dev_tools` | gpu | `dev` | Dev packages, Rust, CMake and Neovim snaps, LLVM, tree-sitter, Miniconda, side-by-side GCC |
| `truenas_mounts` | gpu, services | `storage` | SMB credentials file, mountpoints, CIFS `fstab` entries with automount |
| `project_sync` | gpu | `projects` | `project-pull` / `project-push` commands |
| `github_ssh` | gpu | `github` | Persistent GitHub SSH identity and pinned host key |
| `nvidia_cuda` | gpu | `nvidia`, `cuda` | NVIDIA driver and CUDA toolkit |
| `jupyter` | gpu | `jupyter` | JupyterLab Conda env and systemd service |
| `post_install` | gpu | `post` | Git identity, Neovim config, dotfiles, tmux, clangd, vcpkg, OpenCode |
| `tailscale` | infra | `tailscale` | Tailscale with automatic updates, IP forwarding, subnet route and exit node |
| `adguard` | infra | `adguard`, `dns` | Pinned AdGuard Home, first-run setup, DNS rewrites |
| `service_appdata_restore` | services | `never`, `restore` | Guarded fresh-VM appdata restore |
| `docker` | services | `docker`, `services` | Pinned Docker Engine, CIFS storage gate, `proxy` network |
| `nvidia_container` | services | `nvidia`, `services` | NVIDIA driver and Container Toolkit for Plex/Jellyfin |
| `arr_stack` | services | `arr`, `services` | Plex, Jellyfin, Seerr, Plex Auto Languages, Radarr, Sonarr, Tautulli, Bazarr, Prowlarr |
| `downloads_stack` | services | `downloads`, `services` | Gluetun (PIA) and qBittorrent |
| `reverse_proxy` | services | `proxy`, `services` | Caddy with the Cloudflare DNS module |
| `monitoring_stack` | services | `monitoring`, `services` | Homepage and Uptime Kuma |
| `service_backups` | services | `backups`, `services` | Daily appdata archive to TrueNAS |
| `unattended_updates` | gpu, services | `updates` (also `services` on Ardougne) | What Ubuntu updates in the background, when, and whether it reboots |

`nvidia_container` runs only when `nvidia_container_enabled` is true, which it
is for the services group.

## Pages

- [Vault](vault.md): secret variables and how to edit them.
- [Provisioning](provisioning.md): full and targeted runs, fresh-VM expectations,
  verification.
- [Network Configuration](network.md): `network.yml` and changing IP addresses.
- [Updating Pinned Software](updating-pins.md): version pins and how to find
  new ones.
