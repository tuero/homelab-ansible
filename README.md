# Homelab Ansible

This repository configures Ubuntu VMs that already exist in Proxmox. Proxmox, Cloud-Init, TrueNAS datasets/shares, DHCP/static addressing, and GPU PCI passthrough are external prerequisites.

## Managed Hosts

| Group | Inventory host | IP | Role |
| --- | --- | --- | --- |
| `gpu_servers` | `gpu-server` | `192.168.2.111` | CUDA development and JupyterLab |
| `infra_servers` | `infra` | `192.168.2.211` | Tailscale and AdGuard Home |
| `services_servers` | `services` | `192.168.2.212` | Docker services |

Target topology: Keldagrim (`192.168.2.110`) hosts Varrock (GPU VM,
`192.168.2.111`). Prifddinas (`192.168.2.210`) hosts Lumbridge (infra VM,
`192.168.2.211`) and Ardougne (services VM, `192.168.2.212`). VM hostnames
and inventory aliases remain unchanged. See the Homelab notes' **Future Proxmox
Split** checklist for the manual migration and network cutover.

Cloud-Init creates user `tuero` and installs the controller's initial SSH key. Ansible manages configuration from that point.

Infra uses a static Cloud-Init address (`ip=192.168.2.211/24,gw=192.168.2.1`)
with NIC MAC `02:24:11:3C:91:94` and initial DNS `192.168.2.1`.
Keep static host addresses outside Bell's DHCP allocation range. After the
VM move, the AdGuard role migrates its persisted listener configuration
from `192.168.2.236` to `192.168.2.211`. Switch modem DNS to `192.168.2.211` only after
both public and internal queries directly against AdGuard succeed. Configure
Tailscale split DNS for `tuerolab.ca` with nameserver `192.168.2.211`.

## Network Address Configuration

**Edit `group_vars/all/network.yml` when a host IP or network range changes.**
Ansible automatically loads this file for every managed host. `homelab_ips`
contains the Proxmox, GPU, infra, services, and TrueNAS addresses; inventory
connections, AdGuard rewrites/listeners, Caddy upstreams, TrueNAS mounts, and
Homepage all reference that map. LAN/Tailscale ranges and the shared Caddy
admin allowlist are defined in the same file.

For example, inventory uses `ansible_host: "{{ homelab_ips.services }}"` and
Caddy uses `upstream: "{{ homelab_ips.infra }}:3001"`. Update the map entry
instead of editing these consumers.

When moving infra, set `homelab_infra_previous_ip` to its old address so the
AdGuard role can migrate its persisted listener; set it to `""` when no migration
is needed. Change the actual host/guest networking separately, then apply the
affected roles. Bell DNS and Tailscale split DNS are manual settings, and the
address tables/examples in the notes and README should be kept in sync.

## Vault

The encrypted shared Vault is `group_vars/all/vault.yml`. Active roles require:

```yaml
vault_truenas_smb_password
vault_github_private_key
vault_github_public_key
vault_jupyter_password_hash
vault_adguard_password
vault_pia_username
vault_pia_password
vault_cloudflare_api_token
```

Create it only on a fresh checkout:

```bash
test ! -e group_vars/all/vault.yml \
  && cp group_vars/all/vault.yml.example group_vars/all/vault.yml \
  && ansible-vault encrypt group_vars/all/vault.yml
```

Edit an existing Vault with:

```bash
ansible-vault edit group_vars/all/vault.yml
```

## Normal Provisioning

`run.sh` installs the required Galaxy collections and asks for the Vault password:

```bash
./run.sh
./run.sh --limit gpu_servers
./run.sh --limit infra_servers
./run.sh --limit services_servers
```

The services role order is:

```text
truenas_mounts
service_appdata_restore   # recovery only; skipped by normal runs
docker
nvidia_container         # enabled for the passed-through Plex GPU
arr_stack
downloads_stack
reverse_proxy
monitoring_stack
service_backups
```

Tag-only runs assume their prerequisites already exist. Use a full host-group run for ordinary fresh provisioning.

### Plex

Plex is hosted on Ardougne, the services VM (`192.168.2.212`), in the
`arr_stack` Compose project, with `/mnt/media` mounted at
`/media` and persistent settings, library metadata, and watch history under
`/srv/docker/appdata/plex`. Its appdata is included in daily backups and
fresh-VM restore checks. `VERSION=docker` keeps updates tied to the pinned image.

Run all commands in this section on the Mac that runs Ansible, from
`~/Documents/homelab-ansible`. Ansible connects to the managed VMs over SSH;
the claim-token commands run locally on the Mac.

On an already provisioned homelab, update DNS and deploy the media images
before generating the short-lived first-run claim token:

```bash
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags nvidia,arr,proxy,monitoring,backups
```

For a new server, get a token from <https://plex.tv/claim>, then run within four
minutes (the prompt avoids putting the token in shell history):

```bash
printf 'Plex claim token: '
read -r -s PLEX_CLAIM; printf '\n'
export PLEX_CLAIM
./run.sh --limit services_servers --tags arr
unset PLEX_CLAIM
```

This block works in macOS's default Zsh and in Bash. Paste the token at the
prompt; input is hidden. Ansible writes it to a mode-`0600` `plex.env`
file and suppresses claim-related task output. Subsequent runs without the
environment variable clear the token; an already claimed or restored server
does not need another token.

Open `https://plex.tuerolab.ca/web` (direct access:
`http://192.168.2.212:32400/web`), sign in, and create libraries using paths such
as `/media/Movies`, `/media/TV Shows`, and `/media/Anime`. In Plex's advanced
**Settings > Network**, set **Custom server access URLs** to
`https://plex.tuerolab.ca:443` so clients can discover the proxy address.
Tautulli can connect directly to host `plex`, port `32400`, with SSL disabled
on the shared Docker network. Run and verify an appdata backup after setup.

When migrating an existing Plex installation, transfer its complete Plex Media
Server data directory while both instances are stopped, preserving the server
preferences and database. In this container it belongs under
`/srv/docker/appdata/plex/Library/Application Support/Plex Media Server`, owned
by the configured service user. Use a Plex version at least as new as the
source server. Restoring this data retains server identity, metadata, and watch
history; a claim token alone does not migrate them. Disable automatic trash
emptying before changing library paths to `/media/...`, then verify libraries,
playback, and Tautulli before retiring the source instance. Only one instance
using the migrated server identity should run at a time.

#### NVIDIA Hardware Transcoding

Once the GPU is passed through to Ardougne in Proxmox, run this on the Mac:

```bash
./run.sh --limit services_servers --tags nvidia,arr
```

The `nvidia_container` role installs the Ubuntu NVIDIA driver and pinned NVIDIA
Container Toolkit, reboots the VM if the driver changes or a reboot is pending,
verifies `nvidia-smi`, and configures Docker's NVIDIA runtime without replacing
other daemon settings. Docker restarts when its runtime configuration or toolkit
changes, briefly interrupting containers. Docker must already be installed for
this scoped command; use the full services-group run for a fresh VM.

The services group enables `nvidia_container_enabled` and derives
`arr_plex_nvidia_enabled` and `arr_jellyfin_nvidia_enabled` from it. Both media
servers receive `runtime: nvidia`, GPU visibility, and video/compute/utility
capabilities. The ARR role verifies GPU access with `nvidia-smi` inside both
containers. Set `nvidia_container_enabled: false` to deploy without NVIDIA GPU
access; this does not uninstall existing drivers.

The driver branch is selected with `nvidia_container_driver_package` (default
`nvidia-driver-595-open`, supporting the GTX 1660). The four Container Toolkit
packages share `nvidia_container_toolkit_version` in
`roles/nvidia_container/defaults/main.yml`; update that pin together after
reviewing the NVIDIA release and checking available APT versions.

In Plex's advanced **Settings > Transcoder**, enable hardware acceleration,
hardware-accelerated encoding, and HDR tone mapping. Select the NVIDIA device
if offered. Plex Pass is required. Force a 4K-to-1080p transcode and check for
`(hw)` in the expanded playback details; test subtitles separately.

### Jellyfin and Seerr

Jellyfin and Seerr run alongside Plex in the `arr` Compose project. Seerr is the
maintained successor to Overseerr/Jellyseerr and was selected for this setup.

From the Mac controller, deploy DNS, GPU support, the applications, Caddy,
Homepage links, and backup configuration:

```bash
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags nvidia,arr,proxy,monitoring,backups
```

The NVIDIA role can reboot Ardougne and restart Docker when driver/runtime
changes require it. If its existing GPU setup is current, it is reused.

| Service | HTTPS URL | Direct access | Appdata |
| --- | --- | --- | --- |
| Jellyfin | `https://jellyfin.tuerolab.ca` | `http://192.168.2.212:8096` | `/srv/docker/appdata/jellyfin` |
| Seerr | `https://seerr.tuerolab.ca` | `http://192.168.2.212:5055` | `/srv/docker/appdata/seerr` |

For a blank Jellyfin install:

1. Complete the wizard, create an administrator, and add libraries from
   `/media/Movies`, `/media/TV Shows`, `/media/Anime`, etc. These are the same
   TrueNAS files used by Plex; Jellyfin accounts and watch history are separate.
2. In **Dashboard > Playback > Transcoding**, select **NVIDIA NVENC**, enable
   hardware encoding and supported decoding formats (including HEVC 10-bit),
   and enable tone mapping for HDR-to-SDR playback. The GTX 1660 has no AV1
   hardware support; leave AV1 hardware decoding/encoding disabled.
3. Set the transcode path to `/transcode`, backed by local
   `/srv/docker/cache/jellyfin` outside appdata backups. The directory is
   recreated by Ansible during recovery. Media is mounted at `/media`.
4. Verify `docker exec jellyfin nvidia-smi` on Ardougne and force a 4K-to-1080p
   transcode. Plex and Jellyfin share the same GPU, VRAM, and encoder capacity;
   no second Proxmox passthrough is needed. Jellyfin hardware transcoding does
   not require Plex Pass.

For a blank Seerr install, open its wizard and choose Plex or Jellyfin as the
media-server integration. Use internal Docker addresses with SSL disabled:

| Integration | Host | Port |
| --- | --- | --- |
| Plex | `plex` | `32400` |
| Jellyfin | `jellyfin` | `8096` |
| Radarr | `radarr` | `7878` |
| Sonarr | `sonarr` | `8989` |

Configure Radarr/Sonarr API keys, default quality profiles, and root folders
from their existing configuration. Seerr manages requests through their APIs
and does not need a media bind mount. Its `/app/config` directory is mounted
from appdata and runs as the service UID/GID.

Both services are stopped with the `arr` project for consistent appdata backups,
and their directories are required by restore checks. After deployment/setup,
run and verify `service-appdata-backup.service` on Ardougne to publish a new
archive containing both directories; older archives lack these required paths.
On recovery, verify Jellyfin users/libraries/playback and Seerr users, requests,
and service integrations. Homepage includes links and HTTP reachability checks;
no additional Vault keys are required for these entries.

### Plex Auto Languages

[Plex Auto Languages](https://github.com/RemiRigal/Plex-Auto-Languages) runs as
`plex-auto-languages` in the `arr` project and connects to `http://plex:32400`.
When a user selects audio/subtitle tracks during TV playback, it propagates
those preferences across that show for that user. It selects existing tracks;
it does not download subtitles or modify media files.

It reuses `vault_homepage_plex_token`, which must be the persistent Plex server
owner's `X-Plex-Token`, not a claim token. Set it with
`ansible-vault edit group_vars/all/vault.yml` if it is not already configured.
To use a separate owner token, override `arr_plex_auto_languages_token` with
another Vault-backed variable.

Run on the Mac controller:

```bash
./run.sh --limit services_servers --tags arr,backups
```

The defaults `arr_plex_auto_languages_update_level: show` and
`arr_plex_auto_languages_update_strategy: all` apply to all episodes of a show.
Use `season` to limit changes to the current season, or `next` to update only
subsequent episodes. Play and library-scan triggers are enabled. Audio choices
are propagated along with subtitle choices. Change the tracks while an episode
is playing, then check another episode of that show using the same Plex user.

Configuration and cached state are stored in
`/srv/docker/appdata/plex-auto-languages` and included in backup/restore checks.
Ansible restarts the helper when its configuration changes. It runs without a
published port or a Web UI. Inspect it from Ardougne with:

```bash
docker compose --project-directory /srv/docker/compose/arr logs --tail 100 plex-auto-languages
```

### Tautulli

Tautulli runs alongside Radarr and Sonarr in the `arr_stack` Compose project.
To add it to an already provisioned homelab, update DNS and deploy the service,
proxy, Homepage entry, and backup configuration:

```bash
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags arr,proxy,monitoring,backups
```

Open `https://tautulli.tuerolab.ca` and complete the setup wizard to connect your
Plex account and server. Its Web UI also listens on the services VM's port `8181`.
Settings and history persist in `/srv/docker/appdata/tautulli` and are included
in the daily appdata backup and fresh-VM restore checks. After deployment, run
and verify a backup so the recoverable archive includes Tautulli.

## Docker Startup And Network Storage

The services VM prevents Docker from starting until every path in `docker_required_cifs_mounts` is mounted as CIFS and responds to a directory read.
This handles full-site restarts where the VM boots before TrueNAS is ready.
The check retries instead of relying on a fixed Proxmox startup delay.

The following containers require `/mnt/media`:

| Container | Storage use |
| --- | --- |
| Radarr | Movie library import and management |
| Sonarr | Series library import and management |
| Plex | Media library scanning and streaming |
| Jellyfin | Media library scanning and streaming |
| Bazarr | Media scanning and subtitle management |
| qBittorrent | Download storage |

Docker bind mounts use private propagation by default.
If one of these containers starts against a failed automount, mounting the share later on the host does not repair the container's mount.
Gating Docker avoids containers that appear healthy but cannot access `/media`.

The readiness service gates the Docker daemon, so all containers on the VM are postponed even if they do not use network storage.
When adding a container that uses the existing `/mnt/media` mount, no startup configuration change is needed, but add it to the dependency table above.
When adding a different required CIFS mount, add its absolute host path to `docker_required_cifs_mounts` in `group_vars/services_servers/vars.yml`.
A container without network-storage bind mounts needs no additional entry.

To diagnose startup waiting on the services VM:

```bash
systemctl status docker-storage-ready.service docker.service
journalctl -b -u docker-storage-ready.service
findmnt -n -t cifs --target /mnt/media
```

## Updating Pinned Software

Ansible converges each managed service to the version or image reference in its role variables.
Updating a pin does not happen automatically: review the release, update the listed variable, take a backup for stateful services, and run the scoped command.
The same command installs a fresh host or updates an existing one without deleting persistent application data.

| Software | Pin variable(s) | Command |
| --- | --- | --- |
| AdGuard Home | `adguardhome_version` in `roles/adguard/defaults/main.yml` | `./run.sh --limit infra_servers --tags adguard` |
| Tailscale | `tailscale_version` in `roles/tailscale/defaults/main.yml` | `./run.sh --limit infra_servers --tags tailscale` |
| Docker Engine and plugins | `docker_ce_version`, `docker_containerd_version`, `docker_buildx_version`, `docker_compose_version` in `roles/docker/defaults/main.yml` | `./run.sh --limit services_servers --tags docker` |
| Plex, Jellyfin, Seerr, Radarr, Sonarr, Tautulli, Bazarr, Prowlarr | `arr_images.<service>` in `roles/arr_stack/defaults/main.yml` | `./run.sh --limit services_servers --tags arr` |
| Plex Auto Languages | `arr_images.plex_auto_languages` in `roles/arr_stack/defaults/main.yml` | `./run.sh --limit services_servers --tags arr` |
| Gluetun and qBittorrent | `gluetun_image`, `qbittorrent_image` in `roles/downloads_stack/defaults/main.yml` | `./run.sh --limit services_servers --tags downloads` |
| Caddy and Cloudflare module | `caddy_version`, `caddy_cloudflare_module_version` in `roles/reverse_proxy/defaults/main.yml` | `./run.sh --limit services_servers --tags proxy` |
| Homepage and Uptime Kuma | `homepage_image`, `uptime_kuma_image` in `roles/monitoring_stack/defaults/main.yml` | `./run.sh --limit services_servers --tags monitoring` |
| LLVM and GCC | `llvm_version`, `gcc_version` in `group_vars/gpu_servers/vars.yml` | `./run.sh --limit gpu_servers --tags dev` |
| NVIDIA driver and CUDA toolkit | `nvidia_driver_package`, `cuda_toolkit_version`, `cuda_toolkit_package_version` in `group_vars/gpu_servers/vars.yml` | `./run.sh --limit gpu_servers --tags cuda` |
| Plex/Jellyfin NVIDIA driver and Container Toolkit | `nvidia_container_driver_package`, `nvidia_container_toolkit_version` in `roles/nvidia_container/defaults/main.yml` | `./run.sh --limit services_servers --tags nvidia,arr` |
| JupyterLab environment | `jupyter_python_version`, `jupyterlab_version`, `jupyter_ipykernel_version` in `group_vars/gpu_servers/vars.yml` | `./run.sh --limit gpu_servers --tags jupyter` |

Docker references use a release tag and immutable digest.
Update both together after reviewing the upstream release.
The Compose roles pull the requested image and recreate only changed containers; bind-mounted appdata remains under `/srv/docker/appdata`.

### Finding Container Image Pins

From the Mac controller, use the helper with a LinuxServer service name:

```bash
./image-pin.sh radarr
./image-pin.sh plex
```

It fetches the latest LinuxServer release tag and resolves its image-index
digest using Docker Buildx over SSH on Ardougne (`tuero@192.168.2.113`).
The output is the complete image reference to copy into the role variable.
The controller needs `curl`, `python3`, and `ssh`.

For LinuxServer images, use its latest GitHub release to obtain the complete container tag, including the LinuxServer `-ls` revision.
Then query the image index digest through Docker on the services VM. Set `service` to `plex`, `jellyfin`, `radarr`, `sonarr`, `tautulli`, `bazarr`, `prowlarr`, or `qbittorrent`:

```bash
service=radarr
tag="$(curl -fsSL "https://api.github.com/repos/linuxserver/docker-${service}/releases/latest" \
  | python3 -c 'import json, sys; print(json.load(sys.stdin)["tag_name"])')"
digest="$(ssh tuero@192.168.2.212 \
  "docker buildx imagetools inspect --format '{{.Manifest.Digest}}' lscr.io/linuxserver/${service}:${tag}")"
printf 'lscr.io/linuxserver/%s:%s@%s\n' "$service" "$tag" "$digest"
```

For example, the command prints a complete value suitable for an Ansible variable:

```text
lscr.io/linuxserver/radarr:6.4.4.10685-ls318@sha256:adb6c09d6b729ea5e642c99cea35af72702ef476bf4763f153299ac5db9f0b4f
```

For non-LinuxServer images, first select and review a release tag from the upstream release page, then resolve that exact tag rather than `latest`:

| Variable | Image | Release source |
| --- | --- | --- |
| `gluetun_image` | `qmcgaw/gluetun` | `qdm12/gluetun` GitHub releases |
| `homepage_image` | `ghcr.io/gethomepage/homepage` | `gethomepage/homepage` GitHub releases |
| `uptime_kuma_image` | `louislam/uptime-kuma` | `louislam/uptime-kuma` GitHub releases |
| `arr_images.plex_auto_languages` | `remirigal/plex-auto-languages` | `RemiRigal/Plex-Auto-Languages` GitHub releases |
| `arr_images.seerr` | `ghcr.io/seerr-team/seerr` | `seerr-team/seerr` GitHub releases |

```bash
image=qmcgaw/gluetun
tag=v3.41.3
digest="$(ssh tuero@192.168.2.212 \
  "docker buildx imagetools inspect --format '{{.Manifest.Digest}}' ${image}:${tag}")"
printf '%s:%s@%s\n' "$image" "$tag" "$digest"
```

The digest reported by `.Manifest.Digest` is the multi-platform image-index digest used by this repository.
Do not substitute one of the architecture or attestation digests shown by the unformatted `imagetools inspect` output.
After updating the corresponding role variable, take a backup and run the scoped command from the table above.

Before updating a stateful services-VM application, run and verify its backup:

```bash
ssh tuero@192.168.2.212 sudo systemctl start service-appdata-backup.service
ssh tuero@192.168.2.212 systemctl status service-appdata-backup.service
```

Verify the service version and health after deployment, then commit the updated pin.
Package repositories can eventually discard old versions, so retain a VM backup when changing host packages or drivers.

### Finding APT Package Pins

APT package versions are repository version strings, not release numbers.
Do not construct or increment them manually: copy a version reported by the configured repository.
Check the candidate and available versions before changing a pin:

```bash
apt-cache policy <package>
apt-cache madison <package>
```

For an LLVM major-version update, change `llvm_version` and run the development role.
The role configures the matching apt.llvm.org repository, then installs the current packages for that major:

```bash
./run.sh --limit gpu_servers --tags dev
```

Use the same approach for the exact pins in the update table:

```bash
# Infra VM
apt-cache policy tailscale

# Services VM
for package in docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; do
  apt-cache policy "$package"
done

# GPU VM
apt-cache policy nvidia-driver-595-open cuda-toolkit-13-3
```

The LLVM major version is intentional; apt.llvm.org package build strings are not pinned because a new major's repository must be configured before APT can discover its candidate version.

The NVIDIA driver package fixes the driver branch (`nvidia-driver-595-open`) without pinning a patch version. OS upgrades can install newer patch releases within that branch, and the NVIDIA role accepts an already installed version rather than downgrading it. The role reboots when its driver installation changes or `/var/run/reboot-required` exists, including when run on its own with `--tags cuda`. The CUDA toolkit retains its exact package version pin.

## Project Workspace Sync

TrueNAS provides canonical, snapshot-protected project trees through the `projects` SMB share mounted at `/mnt/projects` on Varrock.
The local workspace is `~/projects`; build there rather than on SMB. Create the TrueNAS `projects` share before deploying its mount and helper commands:

```bash
./run.sh --limit gpu_servers --tags storage,projects
```

The commands are directional and preview by default.
Review the itemized `rsync` output, then repeat with `--apply` to make the destination match the source:

```bash
project-pull example-project
project-pull example-project --apply

project-push example-project
project-push example-project --apply
```

`.git` directories are synchronized. Generated build and cache paths are excluded through `project_sync_excludes` in `group_vars/gpu_servers/vars.yml`.
Symlinks are preserved through CIFS `mfsymlinks`.
A project-root `compile_commands.json` symlink is synchronized, while its generated target under an excluded build directory is not; the link remains dangling until the local build recreates its target.
The SMB transport does not preserve POSIX ownership or modes; see the GPU VM project-workspace documentation for Git executable-bit and symlink guidance.
When seeding `projects` from a TrueNAS root shell, recursively assign imported children to the `tuero` SMB user or reapply the dataset ACL recursively.
Dataset ownership does not change existing child ownership; root-owned imports can be readable but reject updates and `rsync` deletions from Varrock.

## Services Backup

The `service_backups` role creates a daily systemd timer.
It quiesces the managed Compose stacks, stages `/srv/docker/appdata`, then publishes one compressed archive to:

```text
/mnt/service-backups/ardougne/appdata/current/
├── appdata.tar.zst
├── appdata.tar.zst.sha256
├── manifest.yml
└── success.yml

/mnt/service-backups/ardougne/appdata/.last-success
```

The archive preserves Unix metadata internally. TrueNAS snapshots, not Ansible, provide historical retention.

Verify or run it manually on Ardougne:

```bash
timedatectl
systemctl list-timers service-appdata-backup.timer
sudo systemctl start service-appdata-backup.service
systemctl status service-appdata-backup.service
journalctl -u service-appdata-backup.service
```

## Recover a Fresh Services VM

The restore role is deliberately fresh-VM-only.
It refuses to run when `/srv/docker/appdata` contains data, Docker containers are running, or the published archive is incomplete.

1. Create/restore the Ubuntu VM in Proxmox and ensure its inventory address is reachable.
2. Install the common base and TrueNAS mounts:

```bash
./run.sh --limit services_servers --tags common,storage
```

3. Validate the restore preflight without changing appdata:

```bash
./run.sh \
  --limit services_servers \
  --tags restore \
  --check \
  -e service_restore_enabled=true \
  -e service_restore_confirmation=RESTORE_ardougne_TO_services
```

4. Restore the archive:

```bash
./run.sh \
  --limit services_servers \
  --tags restore \
  -e service_restore_enabled=true \
  -e service_restore_confirmation=RESTORE_ardougne_TO_services
```

5. Recreate Docker, Compose files, generated secrets, and services:

```bash
./run.sh --limit services_servers --tags docker,nvidia,arr,downloads,proxy,monitoring
```

6. Validate applications, media access, Gluetun, qBittorrent forwarding, and Caddy.
Enable backups only after validation:

```bash
./run.sh --limit services_servers --tags backups
```

Do not use this restore path to repair a running services VM. Restore a Proxmox VM backup, or perform a separate, deliberate in-place recovery procedure.
