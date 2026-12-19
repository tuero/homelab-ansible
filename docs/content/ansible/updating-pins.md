# Updating Pinned Software

Ansible converges each service to the version or image reference in its role
variables. Nothing upgrades automatically. To update:

1. Review the upstream release.
2. Update the pin variable.
3. For stateful services, run and verify a backup.
4. Run the scoped command.
5. Verify the version and health, then commit the pin.

The same command installs a fresh host or updates an existing one without
deleting persistent application data.

## Pin Reference

| Software | Pin variable(s) | Command |
| --- | --- | --- |
| AdGuard Home | `adguardhome_version` (`roles/adguard/defaults`) | `./run.sh --limit infra_servers --tags adguard` |
| Tailscale | `tailscale_version` (`roles/tailscale/defaults`) | `./run.sh --limit infra_servers --tags tailscale` |
| Docker Engine and plugins | `docker_ce_version`, `docker_containerd_version`, `docker_buildx_version`, `docker_compose_version` (`roles/docker/defaults`) | `./run.sh --limit services_servers --tags docker` |
| Plex, Jellyfin, Seerr, Radarr, Sonarr, Tautulli, Bazarr, Prowlarr, Plex Auto Languages | `arr_images.<service>` (`roles/arr_stack/defaults`) | `./run.sh --limit services_servers --tags arr` |
| Gluetun and qBittorrent | `gluetun_image`, `qbittorrent_image` (`roles/downloads_stack/defaults`) | `./run.sh --limit services_servers --tags downloads` |
| Caddy and Cloudflare module | `caddy_version`, `caddy_cloudflare_module_version` (`roles/reverse_proxy/defaults`) | `./run.sh --limit services_servers --tags proxy` |
| Homepage and Uptime Kuma | `homepage_image`, `uptime_kuma_image` (`roles/monitoring_stack/defaults`) | `./run.sh --limit services_servers --tags monitoring` |
| Plex/Jellyfin NVIDIA driver and Container Toolkit | `nvidia_container_driver_package`, `nvidia_container_toolkit_version` (`roles/nvidia_container/defaults`) | `./run.sh --limit services_servers --tags nvidia,arr` |
| LLVM and GCC | `llvm_version`, `gcc_version` (`group_vars/gpu_servers`) | `./run.sh --limit gpu_servers --tags dev` |
| NVIDIA driver and CUDA toolkit | `nvidia_driver_package`, `cuda_toolkit_version`, `cuda_toolkit_package_version` (`group_vars/gpu_servers`) | `./run.sh --limit gpu_servers --tags cuda` |
| JupyterLab environment | `jupyter_python_version`, `jupyterlab_version`, `jupyter_ipykernel_version` (`group_vars/gpu_servers`) | `./run.sh --limit gpu_servers --tags jupyter` |

## Container Images

Docker images are pinned by **release tag and immutable digest**; update both
together. The Compose roles pull the requested image and recreate only changed
containers. Bind-mounted appdata stays under `/srv/docker/appdata`; never
delete application directories to upgrade.

### LinuxServer images

From the controller, `image-pin.sh` prints a complete reference for a
LinuxServer service:

```bash
./image-pin.sh radarr
./image-pin.sh plex
```

It fetches the latest LinuxServer GitHub release tag (including the `-ls`
revision) and resolves its image-index digest with Docker Buildx over SSH on
Ardougne (`tuero@ardougne.tuerolab.ca`). The controller needs `curl`,
`python3`, and `ssh`. Example output:

```text
lscr.io/linuxserver/radarr:6.4.4.10685-ls318@sha256:adb6c09d6b729ea5e642c99cea35af72702ef476bf4763f153299ac5db9f0b4f
```

The equivalent manual steps, for `plex`, `jellyfin`, `radarr`, `sonarr`,
`tautulli`, `bazarr`, `prowlarr`, or `qbittorrent`:

```bash
service=radarr
tag="$(curl -fsSL "https://api.github.com/repos/linuxserver/docker-${service}/releases/latest" \
  | python3 -c 'import json, sys; print(json.load(sys.stdin)["tag_name"])')"
digest="$(ssh tuero@192.168.2.212 \
  "docker buildx imagetools inspect --format '{{.Manifest.Digest}}' lscr.io/linuxserver/${service}:${tag}")"
printf 'lscr.io/linuxserver/%s:%s@%s\n' "$service" "$tag" "$digest"
```

### Other images

Choose and review a release tag upstream, then resolve that exact tag (never
`latest`):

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

!!! warning
    `.Manifest.Digest` is the multi-platform image-index digest this repository
    uses. Do not substitute one of the per-architecture or attestation digests
    shown by the unformatted `imagetools inspect` output.

Caddy is built locally from `caddy:<caddy_version>-builder` with `xcaddy` and
the pinned `caddy-dns/cloudflare` module, so its pins are a version and a module
tag rather than a digest.

### Back up first

Before updating a stateful application on Ardougne:

```bash
ssh tuero@192.168.2.212 sudo systemctl start service-appdata-backup.service
ssh tuero@192.168.2.212 systemctl status service-appdata-backup.service
```

## APT Packages

APT versions are repository version strings, not release numbers. Never
construct or increment them by hand; copy a version the configured repository
reports:

```bash
apt-cache policy <package>
apt-cache madison <package>
```

```bash
# Lumbridge
apt-cache policy tailscale

# Ardougne
for package in docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; do
  apt-cache policy "$package"
done
apt-cache policy nvidia-container-toolkit

# Varrock
apt-cache policy nvidia-driver-595-open cuda-toolkit-13-3
```

The four NVIDIA Container Toolkit packages share
`nvidia_container_toolkit_version`; update them together.

### LLVM

Only the major version is pinned. Change `llvm_version` and run the dev role;
it configures the matching `apt.llvm.org` repository, removes conflicting LLDB
packages from the previous major, and installs `clang`, `clang-format`,
`clangd`, and `clang-tidy` for that major:

```bash
./run.sh --limit gpu_servers --tags dev
```

LLVM build strings are not pinned because a new major's repository must be
configured before APT can discover its candidate version.

### NVIDIA drivers

`nvidia_driver_package` (Varrock) and `nvidia_container_driver_package`
(Ardougne) fix the driver **branch** (`nvidia-driver-595-open`) without pinning
a patch release. OS upgrades can install newer patches within the branch, and
the roles accept an installed version rather than downgrading it. Both roles
reboot the VM when the driver installation changes or
`/var/run/reboot-required` exists. The CUDA toolkit keeps its exact package
version pin.

!!! tip
    Package repositories eventually drop old versions. Take a Proxmox VM backup
    before changing host packages or drivers.
