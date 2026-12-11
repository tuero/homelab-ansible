#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || ! "$1" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]; then
    printf 'Usage: %s <linuxserver-service>\nExample: %s radarr\n' "$0" "$0" >&2
    exit 1
fi

for dependency in curl python3 ssh; do
    if ! command -v "$dependency" >/dev/null 2>&1; then
        printf 'Missing required command: %s\n' "$dependency" >&2
        exit 1
    fi
done

service="$1"
tag="$(curl -fsSL "https://api.github.com/repos/linuxserver/docker-${service}/releases/latest" \
    | python3 -c 'import json, sys; print(json.load(sys.stdin)["tag_name"])')"

# Validate the upstream tag before including it in the remote shell command.
if [[ ! "$tag" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ ]]; then
    printf 'Invalid image tag returned for %s: %s\n' "$service" "$tag" >&2
    exit 1
fi

digest="$(ssh tuero@ardougne.tuerolab.ca \
    "docker buildx imagetools inspect --format '{{.Manifest.Digest}}' lscr.io/linuxserver/${service}:${tag}")"

if [[ ! "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]; then
    printf 'Invalid image-index digest returned for %s: %s\n' "$service" "$digest" >&2
    exit 1
fi

printf 'lscr.io/linuxserver/%s:%s@%s\n' "$service" "$tag" "$digest"
