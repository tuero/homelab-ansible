# Updating Pinned Software

Ansible converges each service to the version or image reference in its role
variables. Nothing pinned upgrades automatically; Tailscale is the exception, as
it is unpinned and [updates itself](../services/infra.md#tailscale). To update:

1. Review the upstream release.
2. Update the pin variable.
3. For stateful services, run and verify a backup.
4. Run the scoped command.
5. Verify the version and health, then commit the pin.

The same command installs a fresh host or updates an existing one without
deleting persistent application data.

## Check for Updates

From the controller:

```bash
./check-updates.sh
```

It compares every pinned container, AdGuard Home, and Caddy with the
latest stable release. For each update it prints the release notes link, the
line to paste into the role defaults, and the deploy command. It only reads:
nothing is edited or deployed.

| Status | Meaning |
| --- | --- |
| `MAJOR` | New major version. Read the release notes for breaking changes first |
| `update` | New minor or patch version |
| `rebuild` | Same application version in a newer container image |
| `pin is newer` | The pin is ahead of the latest stable release |
| `CHECK FAILED` | The lookup failed; the reason is printed at the end |

New containers pinned by tag and digest in `roles/*/defaults/main.yml` are picked
up automatically. If the image and GitHub repository names differ, add the pair
to `SOURCES` in the script. Docker Engine, NVIDIA, CUDA, compiler, and Jupyter
pins are not covered; see [APT Packages](#apt-packages).

## Pin Reference

| Software | Pin variable(s) | Command |
| --- | --- | --- |
| AdGuard Home | `adguardhome_version` (`roles/adguard/defaults`) | `./run.sh --limit infra_servers --tags adguard` |
| Docker Engine and plugins | `docker_ce_version`, `docker_containerd_version`, `docker_buildx_version`, `docker_compose_version` (`roles/docker/defaults`) | `./run.sh --limit services_servers --tags docker` |
| Plex, Jellyfin, Seerr, Radarr, Sonarr, Tautulli, Bazarr, Prowlarr, Plex Auto Languages | `arr_images.<service>` (`roles/arr_stack/defaults`) | `./run.sh --limit services_servers --tags arr` |
| Gluetun and qBittorrent | `gluetun_image`, `qbittorrent_image` (`roles/downloads_stack/defaults`) | `./run.sh --limit services_servers --tags downloads` |
| Caddy and Cloudflare module | `caddy_version`, `caddy_cloudflare_module_version` (`roles/reverse_proxy/defaults`) | `./run.sh --limit services_servers --tags proxy` |
| cloudflared | `cloudflared_image` (`roles/reverse_proxy/defaults`) | `./run.sh --limit services_servers --tags proxy` |
| Homepage and Uptime Kuma | `homepage_image`, `uptime_kuma_image` (`roles/monitoring_stack/defaults`) | `./run.sh --limit services_servers --tags monitoring` |
| Plex/Jellyfin NVIDIA driver and Container Toolkit | `nvidia_container_driver_package`, `nvidia_container_toolkit_version` (`roles/nvidia_container/defaults`) | `./run.sh --limit services_servers --tags nvidia,arr` |
| LLVM and GCC | `llvm_version`, `gcc_version` (`group_vars/gpu_servers`) | `./run.sh --limit gpu_servers --tags dev` |
| NVIDIA driver and CUDA toolkit | `nvidia_driver_branch`, `cuda_toolkit_version`, `cuda_toolkit_package_version` (`group_vars/gpu_servers`) | `./run.sh --limit gpu_servers --tags cuda` |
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
| `cloudflared_image` | `cloudflare/cloudflared` | `cloudflare/cloudflared` GitHub releases |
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
# Ardougne
for package in docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; do
  apt-cache policy "$package"
done
apt-cache policy nvidia-container-toolkit

# Varrock
apt-cache policy nvidia-driver-620-open linux-modules-nvidia-620-open-generic cuda-toolkit-13-5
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

`nvidia_driver_branch` (Varrock, `620-open`) and
`nvidia_container_driver_package` (Ardougne, `nvidia-driver-595-open`) fix the
driver **branch** without pinning a patch release. OS upgrades can install newer
patches within the branch, and the roles accept an installed version rather than
downgrading it. Playbook runs reboot the VM when the loaded driver differs from
the installed one or `/var/run/reboot-required` exists. The CUDA toolkit keeps its exact package
version pin.

On Varrock, the driver and toolkit pins depend on each other. The driver must
support at least the toolkit's CUDA version (shown by `nvidia-smi` as `CUDA Version`,
or `CUDA UMD Version` on newer drivers);
otherwise kernels can fail to launch with `the provided PTX was compiled with an
unsupported toolchain`. A newer driver with an older toolkit is fine. The
`nvidia_cuda` role stops with an error when the driver is too old.

A driver update without a reboot leaves the old kernel module loaded next to new
libraries. GPU programs and containers then fail to start with `Driver/library
version mismatch`. The `unattended_updates` role prevents this differently on
each VM:

| VM | Background updates | Reboot |
| --- | --- | --- |
| Ardougne | Everything, daily at 03:45 | Right after the update if needed, before the 04:30 backup |
| Varrock | Everything except NVIDIA and kernel packages | Only during playbook runs, so GPU jobs are not killed |

Run the playbook on Varrock regularly, because its kernel security fixes wait for
it: `./run.sh --limit gpu_servers --tags common,nvidia`.

On Ardougne, `/usr/local/sbin/reboot-after-upgrade` refuses to reboot if the
newest kernel has no matching NVIDIA module. Check it with:

```bash
sudo reboot-after-upgrade --check
journalctl -u apt-daily-upgrade.service
```

!!! tip
    Package repositories eventually drop old versions. Take a Proxmox VM backup
    before changing host packages or drivers.

## Updating CUDA on Varrock

The driver must always support the toolkit's CUDA version or newer. Skipping
releases is fine; update for a needed feature, fix, or hardware support. The
examples move from CUDA 13.5 to 13.6; substitute the target version.

### 1. Check compatibility

In NVIDIA's CUDA release notes and Linux installation guide, confirm that the
target toolkit supports:

- [ ] an available driver branch (note the driver version listed for the toolkit)
- [ ] Varrock's Ubuntu release
- [ ] Ubuntu's default GCC (`/usr/bin/gcc --version`), and ideally the side-by-side GCC
- [ ] the RTX 3090 (Ampere, `sm_86`)

For a new major version, also check for removed APIs and wait until the
libraries in use support it.

### 2. Find the package versions

On Varrock:

```bash
sudo apt update
nvidia-smi | grep CUDA                # newest CUDA the current driver supports
apt-cache madison cuda-toolkit-13-6   # exact toolkit package version
ubuntu-drivers devices                # driver branches Ubuntu offers
```

Keep the current driver branch if it already supports the target version.
Otherwise choose a newer `-open` branch, confirm that both packages exist, and
preview the change:

```bash
branch=620-open
apt-cache policy "nvidia-driver-${branch}" "linux-modules-nvidia-${branch}-generic"
apt-get -s install "nvidia-driver-${branch}" "linux-modules-nvidia-${branch}-generic"
```

The modules package can also install a newer kernel.

### 3. Update the pins

In `group_vars/gpu_servers/vars.yml`:

| Variable | Value |
| --- | --- |
| `cuda_toolkit_version` | Major and minor with a hyphen, such as `13-6` |
| `cuda_toolkit_package_version` | Copied exactly from `apt-cache madison` |
| `nvidia_driver_branch` | Changed only if the current driver is too old |

Add the Ubuntu release to `cuda_distro_map` if it is new. Then update the
versions mentioned in that file's comments, this page, and the
[GPU VM](../services/gpu.md) page:

```bash
grep -rnE "13[.-]5|620-open" group_vars/gpu_servers docs/content   # old versions
```

### 4. Back up and apply

Commit the pins, take a Proxmox backup of VM `101`, and save open work: the run
reboots Varrock if the driver changes or a reboot is pending.

```bash
./run.sh --limit gpu_servers --tags cuda
```

The role installs the driver, reboots if needed, checks that the driver supports
the toolkit, and only then installs the toolkit and makes it active.

### 5. Verify

In a new shell on Varrock:

```bash
nvidia-smi
nvcc --version
readlink -f /usr/local/cuda
```

Rebuild CUDA projects in fresh build directories, because CMake caches the old
compiler details, and run a program that launches a kernel and checks for CUDA
errors. `nvidia-smi` and `nvcc` can both work while kernel launches fail.

### Roll back or clean up

The previous toolkit stays installed in `/usr/local/cuda-<version>`. To roll
back, revert the pin commit and run the same command; the role makes the pinned
toolkit active again. Reverting `nvidia_driver_branch` also reinstalls the old
driver branch and reboots. If Varrock does not come back, restore the VM backup.

Once the new version works, preview removing the old toolkit, and read the
package list before running it without `-s`:

```bash
apt-get -s autoremove --purge cuda-toolkit-13-5
```
