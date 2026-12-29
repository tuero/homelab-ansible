#!/usr/bin/env bash
# List available updates for the pinned containers, AdGuard Home, Tailscale and
# Caddy. Read-only: it prints new pins but never edits files or deploys.
#
# Set GITHUB_TOKEN, or log in with gh, to raise GitHub's limit of 60 requests an
# hour. Each run makes about 20.
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v python3 >/dev/null 2>&1; then
    echo "Missing required command: python3" >&2
    exit 1
fi

if [[ -z "${GITHUB_TOKEN:-}" ]] && command -v gh >/dev/null 2>&1; then
    GITHUB_TOKEN="$(gh auth token --hostname github.com 2>/dev/null || true)"
fi
export GITHUB_TOKEN="${GITHUB_TOKEN:-}"

exec python3 - <<'PY'
import glob
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

# Image repository -> GitHub repository, where the two names differ.
# lscr.io/linuxserver/NAME and ghcr.io/OWNER/NAME are worked out automatically.
SOURCES = {
    "qmcgaw/gluetun": "qdm12/gluetun",
    "remirigal/plex-auto-languages": "RemiRigal/Plex-Auto-Languages",
}

# LinuxServer publishes the image; these projects publish the release notes.
NOTES = {
    "bazarr": "https://github.com/morpheus65535/bazarr/releases",
    "jellyfin": "https://github.com/jellyfin/jellyfin/releases",
    "plex": "https://forums.plex.tv/t/plex-media-server/30447",
    "prowlarr": "https://github.com/Prowlarr/Prowlarr/releases",
    "qbittorrent": "https://www.qbittorrent.org/news",
    "radarr": "https://github.com/Radarr/Radarr/releases",
    "sonarr": "https://github.com/Sonarr/Sonarr/releases",
    "tautulli": "https://github.com/Tautulli/Tautulli/releases",
}

# Pins that are plain versions: variable -> GitHub repository.
VERSIONS = {
    "adguardhome_version": "AdguardTeam/AdGuardHome",
    "tailscale_version": "tailscale/tailscale",
    "caddy_version": "caddyserver/caddy",
    "caddy_cloudflare_module_version": "caddy-dns/cloudflare",
}

# Tailscale installs from APT, which can differ from the GitHub release.
TAILSCALE_PACKAGES = (
    "https://pkgs.tailscale.com/stable/ubuntu/dists/resolute/main/"
    "binary-amd64/Packages"
)

COMMANDS = {
    "adguard": "--limit infra_servers --tags adguard",
    "tailscale": "--limit infra_servers --tags tailscale",
    "arr_stack": "--limit services_servers --tags arr",
    "downloads_stack": "--limit services_servers --tags downloads",
    "monitoring_stack": "--limit services_servers --tags monitoring",
    "reverse_proxy": "--limit services_servers --tags proxy",
}

IMAGE_PIN = re.compile(
    r'^\s*(\w+):\s*"?([\w./-]+):([\w.-]+)@(sha256:[0-9a-f]{64})"?\s*$', re.M
)
MANIFESTS = ", ".join(
    [
        "application/vnd.oci.image.index.v1+json",
        "application/vnd.docker.distribution.manifest.list.v2+json",
        "application/vnd.oci.image.manifest.v1+json",
        "application/vnd.docker.distribution.manifest.v2+json",
    ]
)


def request(url, headers=None, method="GET"):
    headers = {"User-Agent": "check-updates", **(headers or {})}
    req = urllib.request.Request(url, headers=headers, method=method)
    return urllib.request.urlopen(req, timeout=20)


def github(path):
    headers = {"Accept": "application/vnd.github+json"}
    if os.environ.get("GITHUB_TOKEN"):
        headers["Authorization"] = "Bearer " + os.environ["GITHUB_TOKEN"]
    with request("https://api.github.com/repos/" + path, headers) as response:
        return json.load(response)


def version(tag):
    """Return the leading dotted number as a tuple: v1.6.0-ls359 -> (1, 6, 0)."""
    match = re.match(r"v?(\d+(?:\.\d+)*)", tag)
    if not match:
        raise ValueError(f"cannot read a version from {tag!r}")
    return tuple(int(part) for part in match[1].split("."))


def latest_tag(repo):
    try:
        return github(repo + "/releases/latest")["tag_name"]
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
    # No GitHub releases, so use the highest stable tag.
    tags = [tag["name"] for tag in github(repo + "/tags?per_page=100")]
    stable = [tag for tag in tags if re.fullmatch(r"v?\d+(\.\d+)+", tag)]
    if not stable:
        raise ValueError("no stable release found")
    return max(stable, key=version)


def latest_tailscale():
    with request(TAILSCALE_PACKAGES) as response:
        text = response.read().decode()
    found = re.findall(r"^Package: tailscale\n(?:.+\n)*?Version: (\S+)", text, re.M)
    if not found:
        raise ValueError("no tailscale package found")
    return max(found, key=version)


def digest(image, tag):
    """Resolve a tag to its image-index digest through the registry API."""
    first, _, rest = image.partition("/")
    if "." in first:
        registry, name = first, rest
    else:
        registry, name = "registry-1.docker.io", image
    # lscr.io only redirects to GitHub's registry.
    if registry == "lscr.io":
        registry = "ghcr.io"
    url = f"https://{registry}/v2/{name}/manifests/{tag}"
    headers = {"Accept": MANIFESTS}
    try:
        response = request(url, headers, "HEAD")
    except urllib.error.HTTPError as error:
        if error.code != 401:
            raise
        challenge = dict(
            re.findall(r'(\w+)="([^"]*)"', error.headers["WWW-Authenticate"])
        )
        query = urllib.parse.urlencode(
            {"service": challenge["service"], "scope": f"repository:{name}:pull"}
        )
        with request(challenge["realm"] + "?" + query) as token_response:
            token = json.load(token_response)["token"]
        headers["Authorization"] = "Bearer " + token
        response = request(url, headers, "HEAD")
    with response:
        value = response.headers.get("Docker-Content-Digest", "")
    if not re.fullmatch(r"sha256:[0-9a-f]{64}", value):
        raise ValueError("registry returned no digest")
    return value


def compare(current, latest):
    old, new = version(current), version(latest)
    if current.lstrip("v") == latest.lstrip("v"):
        return "up to date"
    if new < old:
        return "pin is newer"
    if new == old:
        # LinuxServer restarts its -ls numbers, so do not compare them.
        return "rebuild"
    # A first number like 2026 is a year, not a major version.
    if new[0] != old[0] and old[0] < 2000:
        return "MAJOR"
    return "update"


def find_pins():
    for path in sorted(glob.glob("roles/*/defaults/main.yml")):
        with open(path) as handle:
            text = handle.read()
        role = path.split("/")[1]
        for variable, image, tag, _ in IMAGE_PIN.findall(text):
            name = image.rsplit("/", 1)[1]
            notes = None
            if image.startswith("lscr.io/linuxserver/"):
                repo = "linuxserver/docker-" + name
                notes = NOTES.get(name)
            elif image.startswith("ghcr.io/"):
                repo = image[len("ghcr.io/"):]
            else:
                repo = SOURCES.get(image, image)
            yield dict(name=name, role=role, path=path, variable=variable,
                       image=image, current=tag, repo=repo, notes=notes)
        for variable, repo in VERSIONS.items():
            match = re.search(rf'^{variable}:\s*"?([\w.-]+)"?\s*$', text, re.M)
            if match:
                name = variable[: -len("_version")].replace("_", "-")
                yield dict(name=name, role=role, path=path, variable=variable,
                           image=None, current=match[1], repo=repo, notes=None)


def check(pin):
    try:
        if pin["name"] == "tailscale":
            latest = latest_tailscale()
        else:
            latest = latest_tag(pin["repo"])
        pin["latest"] = latest
        pin["status"] = compare(pin["current"], latest)
        pin["notes"] = (
            pin["notes"] or f"https://github.com/{pin['repo']}/releases"
        )
        if pin["status"] in ("update", "MAJOR", "rebuild"):
            if pin["image"]:
                pin["new"] = (
                    f"{pin['image']}:{latest}@{digest(pin['image'], latest)}"
                )
            else:
                prefix = "v" if pin["current"].startswith("v") else ""
                pin["new"] = prefix + latest.lstrip("v")
    except Exception as error:  # Report it and keep checking the others.
        pin.setdefault("latest", "?")
        pin["status"] = "CHECK FAILED"
        pin["error"] = str(error)
    return pin


pins = list(find_pins())
missing = set(VERSIONS) - {pin["variable"] for pin in pins}
if not pins or missing:
    sys.exit("Could not find these pins: " + (", ".join(sorted(missing)) or "all"))

with ThreadPoolExecutor(8) as pool:
    pins = list(pool.map(check, pins))

ORDER = ["CHECK FAILED", "MAJOR", "update", "rebuild", "pin is newer", "up to date"]
pins.sort(key=lambda pin: (ORDER.index(pin["status"]), pin["name"]))

rows = [("SERVICE", "CURRENT", "LATEST", "STATUS")] + [
    (pin["name"], pin["current"], pin["latest"], pin["status"]) for pin in pins
]
widths = [max(len(row[i]) for row in rows) for i in range(3)]
for row in rows:
    print("  ".join(cell.ljust(width) for cell, width in zip(row, widths)), row[3], sep="  ")

changes = [pin for pin in pins if "new" in pin]
if changes:
    print("\nMAJOR: read the release notes first. rebuild: same app, newer base image.")
    for path in sorted({pin["path"] for pin in changes}):
        print(f"\n{path}")
        group = [pin for pin in changes if pin["path"] == path]
        for pin in group:
            print(f"  # {pin['name']}: {pin['status']}, {pin['notes']}")
            print(f"  {pin['variable']}: \"{pin['new']}\"")
        command = COMMANDS.get(group[0]["role"])
        if command:
            print(f"  Deploy: ./run.sh {command}")

failed = [pin for pin in pins if "error" in pin]
sys.stdout.flush()
for pin in failed:
    print(f"\nCould not check {pin['name']} ({pin['repo']}): {pin['error']}", file=sys.stderr)
sys.exit(1 if failed else 0)
PY
