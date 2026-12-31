# Media (`arr` project)

The `arr` Compose project at `/srv/docker/compose/arr` holds the media servers,
request management, and library automation. All state lives in
`/srv/docker/appdata/<service>`.

| Service | URL | Direct | Appdata | Media mount |
| --- | --- | --- | --- | --- |
| Plex | `https://plex.tuerolab.ca/web` | `:32400` | `plex` → `/config` | `/media` |
| Jellyfin | `https://jellyfin.tuerolab.ca` | `:8096` | `jellyfin` → `/config` | `/media` |
| Seerr | `https://seerr.tuerolab.ca` | `:5055` | `seerr` → `/app/config` | – |
| Plex Auto Languages | – | – | `plex-auto-languages` → `/config` | – |
| Radarr | `https://radarr.tuerolab.ca` | `:7878` | `radarr` → `/config` | `/media` |
| Sonarr | `https://sonarr.tuerolab.ca` | `:8989` | `sonarr` → `/config` | `/media` |
| Tautulli | `https://tautulli.tuerolab.ca` | `:8181` | `tautulli` → `/config` | – |
| Bazarr | `https://bazarr.tuerolab.ca` | `:6767` | `bazarr` → `/config` | `/media` |
| Prowlarr | `https://prowlarr.tuerolab.ca` | `:9696` | `prowlarr` → `/config` | – |

```bash
./run.sh --limit services_servers --tags arr
ssh tuero@ardougne.tuerolab.ca
docker compose --project-directory /srv/docker/compose/arr ps
```

Before deploying, the role confirms `/mnt/media` is a CIFS mount. Containers on
the shared `proxy` network reach each other by service name (for example
`http://plex:32400`, `http://radarr:7878`) with SSL disabled. Radarr, Sonarr,
Bazarr, and Prowlarr settings — indexers, download clients, and media roots —
are created in their web UIs and preserved in appdata.

### Allowed Hosts

Radarr, Sonarr, and Prowlarr only answer requests for the host names and
addresses listed in **Settings › General › Allowed Hosts**. Anything else gets
`400 Bad Request`. Uptime Kuma, Homepage, Seerr, Bazarr, and the apps themselves
connect by container name or LAN address, so list those as well as the public
name:

| App | Allowed Hosts |
| --- | --- |
| Radarr | `radarr, radarr.tuerolab.ca, ardougne.tuerolab.ca, 192.168.2.212` |
| Sonarr | `sonarr, sonarr.tuerolab.ca, ardougne.tuerolab.ca, 192.168.2.212` |
| Prowlarr | `prowlarr, prowlarr.tuerolab.ca, ardougne.tuerolab.ca, 192.168.2.212` |

Do not use `0.0.0.0` to allow everything: Radarr 7 and Prowlarr 3 ignore it. The
setting lives in each app's `config.xml`, so the appdata archive includes it.

## Adding Media Services to an Existing Lab

New services in this project need DNS, the container, a Caddy route, Homepage
entries, and backup coverage. From the controller:

```bash
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags nvidia,arr,proxy,monitoring,backups
```

Then run and verify an appdata backup: older archives lack newly required
directories and fail restore checks.

## Plex

Plex uses the LinuxServer image pinned in `arr_images.plex`; `VERSION=docker`
ties Plex updates to that image. TrueNAS media is mounted at `/media`, and
settings, library metadata, and watch history live in
`/srv/docker/appdata/plex`.

### Claiming a new server

On an already provisioned lab, deploy DNS and the images first so downloads
finish before you generate the short-lived claim token (command above). Then get
a token from <https://plex.tv/claim> and, within four minutes, run on the Mac:

```bash
printf 'Plex claim token: '
read -r -s PLEX_CLAIM; printf '\n'
export PLEX_CLAIM
./run.sh --limit services_servers --tags arr
unset PLEX_CLAIM
```

This works in macOS's default Zsh and in Bash, and keeps the token out of shell
history. Ansible reads `PLEX_CLAIM` on the controller, writes it to a mode-`0600`
`/srv/docker/compose/arr/plex.env`, and suppresses claim-related task output. A
later run without the variable clears the token. A claimed or restored server
never needs another token.

### First-time setup

1. Sign in at `https://plex.tuerolab.ca/web` (direct:
   `http://192.168.2.212:32400/web`).
2. Create libraries from container paths such as `/media/Movies`,
   `/media/TV Shows`, and `/media/Anime`.
3. In advanced **Settings › Network**, set **Custom server access URLs** to
   `https://plex.tuerolab.ca:443` so clients discover the proxy address.
4. Run and verify an appdata backup.

### Migrating an existing Plex server

A claim token claims a fresh server; it does not transfer settings, metadata, or
watch history. To preserve them:

1. Stop both instances. The destination Plex version must be at least as new as
   the source (update `arr_images.plex` first if needed).
2. Copy the complete Plex Media Server data directory, including preferences and
   database, to
   `/srv/docker/appdata/plex/Library/Application Support/Plex Media Server`,
   owned by `tuero`.
3. Run only one instance with the migrated server identity at a time.
4. Disable automatic trash emptying before changing library paths to
   `/media/...`.
5. Verify server ownership, libraries, playback, and Tautulli's connection, then
   back up the destination before retiring the source.

## NVIDIA Hardware Transcoding

Plex and Jellyfin share the GTX 1660 passed through to Ardougne. After the GPU
is attached in Proxmox:

```bash
./run.sh --limit services_servers --tags nvidia,arr
```

The `nvidia_container` role:

- installs `nvidia_container_driver_package` (`nvidia-driver-595-open`) and the
  pinned NVIDIA Container Toolkit;
- reboots Ardougne when the driver changes or a reboot is pending, then
  verifies `nvidia-smi`;
- runs `nvidia-ctk runtime configure --runtime=docker`, preserving other
  `daemon.json` settings, and restarts Docker when the runtime or toolkit
  changes (briefly interrupting containers).

Docker must already be installed for this scoped run; use the full services run
on a fresh VM.

`nvidia_container_enabled: true` (services group) sets both
`arr_plex_nvidia_enabled` and `arr_jellyfin_nvidia_enabled`. Each media server
then gets `runtime: nvidia`, `NVIDIA_VISIBLE_DEVICES=all`, and
`NVIDIA_DRIVER_CAPABILITIES=compute,video,utility`, and the `arr` role runs
`nvidia-smi` inside both containers after deployment. Setting it to `false`
deploys without GPU access but does not uninstall the driver.

**Plex:** in advanced **Settings › Transcoder**, enable hardware acceleration,
hardware-accelerated encoding, and HDR tone mapping, and select the NVIDIA
device if offered. Plex Pass is required. Force a 4K → 1080p (20 Mbps) transcode
and look for `(hw)` in the playback details. Test subtitles separately.

## Jellyfin

Jellyfin uses the LinuxServer image pinned in `arr_images.jellyfin` and
publishes `https://jellyfin.tuerolab.ca` as its server URL. Media files are the
same TrueNAS files Plex uses, but Jellyfin accounts and watch history are
separate. Transcode scratch space is `/transcode`, backed by local
`/srv/docker/cache/jellyfin`, outside appdata backups; Ansible recreates it.

On a blank install:

1. Complete the wizard, create an administrator, and add libraries from
   `/media/Movies`, `/media/TV Shows`, `/media/Anime`, and so on.
2. In **Dashboard › Playback › Transcoding**, select **NVIDIA NVENC**, enable
   hardware encoding and the supported decoding formats (including HEVC 10-bit),
   and enable HDR tone mapping. The GTX 1660 has no AV1 hardware support, so
   leave AV1 decoding/encoding off. Jellyfin needs no Plex Pass.
3. Set the transcode path to `/transcode`.
4. On Ardougne, run `docker exec jellyfin nvidia-smi`, force a 4K → 1080p
   transcode, and check the transcoding logs and GPU activity.
5. In **Dashboard › Scheduled Tasks › Scan Media Library**, replace the default
   12-hour trigger with an interval of 15 minutes. Real-time monitoring does not
   detect files added to an SMB share from another machine, so new content only
   appears after a scan.

Homepage checks `http://jellyfin:8096/health`, and its Jellyfin widget uses
`vault_homepage_jellyfin_token`.

## Seerr

[Seerr](https://docs.seerr.dev/) is the maintained successor to Overseerr and
Jellyseerr. It runs from the official image pinned in `arr_images.seerr` as the
`tuero` UID/GID, with state in `/srv/docker/appdata/seerr` mounted at
`/app/config`. It has a container health check on
`/api/v1/settings/public` and does not mount media.

On a blank install, complete the wizard, choose Plex or Jellyfin as the media
server, and use these internal connections with SSL disabled:

| Integration | Host | Port |
| --- | --- | --- |
| Plex | `plex` | `32400` |
| Jellyfin | `jellyfin` | `8096` |
| Radarr | `radarr` | `7878` |
| Sonarr | `sonarr` | `8989` |

Configure the Radarr/Sonarr API keys, default quality profiles, root folders,
and request permissions, then test a request end to end. Homepage checks
`http://seerr:5055/api/v1/status`; its widget uses `vault_homepage_seer_token`.

## Plex Auto Languages

[Plex Auto Languages](https://github.com/RemiRigal/Plex-Auto-Languages) runs as
`plex-auto-languages` and connects to `http://plex:32400`. When a user picks
audio or subtitle tracks during TV playback, it applies the same choice to that
show's other episodes, per user — for example Japanese audio with English
subtitles across an anime series. It only selects tracks that already exist; it
does not download subtitles or modify files.

It authenticates with `vault_plex_auto_languages_token`, a dedicated plex.tv
device token for the server owner's account (not a claim token).

!!! warning "Do not reuse the server's token"
    plex.tv ties every token to one device. Plex Auto Languages calls plex.tv,
    so if it used the server's own `PlexOnlineToken` (the value of
    `vault_homepage_plex_token`), plex.tv would rewrite the server's device
    record as a `controller`. Plex Web and the apps would then stop listing
    the server after sign-in. Homepage only talks to Plex directly, so it can
    keep the server token.

To create the dedicated token, request a PIN with its own client identifier,
approve it, then read the token:

```bash
CID="plex-auto-languages-$(uuidgen | tr A-Z a-z)"
curl -s -X POST 'https://plex.tv/api/v2/pins?strong=true' \
  -H 'Accept: application/json' -H 'X-Plex-Product: Plex Auto Languages' \
  -H "X-Plex-Client-Identifier: $CID"
# Open https://app.plex.tv/auth#?clientID=$CID&code=<code> and sign in, then:
curl -s "https://plex.tv/api/v2/pins/<id>" \
  -H 'Accept: application/json' -H "X-Plex-Client-Identifier: $CID"
```

Put the returned `authToken` in the Vault as `vault_plex_auto_languages_token`.
It then appears under plex.tv **Authorized Devices** as *Plex Auto Languages*.

| Setting | Default | Alternatives |
| --- | --- | --- |
| `arr_plex_auto_languages_update_level` | `show` | `season` |
| `arr_plex_auto_languages_update_strategy` | `all` | `next` (only later episodes) |

Play and library-scan triggers are on; activity triggers are off. Ansible
renders `config.yaml` (mode `0600`) and restarts the helper when it changes.
There is no web UI or published port. To test, change tracks during an episode
and open another episode of the same show as the same user. Logs:

```bash
docker compose --project-directory /srv/docker/compose/arr logs --tail 100 plex-auto-languages
```

## Tautulli

Tautulli monitors Plex activity and statistics, using the LinuxServer image
pinned in `arr_images.tautulli`. On a blank install, open
`https://tautulli.tuerolab.ca` and complete the wizard; connect to host `plex`,
port `32400`, SSL disabled. Homepage's Tautulli widget uses
`vault_homepage_tautulli_api_key` from **Settings › Web Interface**.

## Backups

The daily backup stops the whole `arr` project before copying appdata, so the
Plex, Jellyfin, Seerr, Tautulli, and *arr databases are captured consistently.
Every service directory above is required by both backup and restore checks.
See [Backups](../operations/backups.md).
