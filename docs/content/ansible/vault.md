# Vault

The shared, encrypted Vault is `group_vars/all/vault.yml`. Because it lives in
`group_vars/all`, every run asks for the Vault password (`run.sh` passes
`--ask-vault-pass`). Never put secret values in documentation or notes.

## Variables

| Variable | Used by | Purpose |
| --- | --- | --- |
| `vault_truenas_smb_password` | `truenas_mounts` | SMB password for user `tuero` |
| `vault_github_private_key` | `github_ssh` | Varrock's persistent GitHub SSH private key |
| `vault_github_public_key` | `github_ssh` | Matching public key |
| `vault_jupyter_password_hash` | `jupyter` | Jupyter Server password hash |
| `vault_adguard_password` | `adguard`, Homepage | AdGuard Home admin password (user `tuero`) |
| `vault_pia_username` | `downloads_stack` | PIA OpenVPN username |
| `vault_pia_password` | `downloads_stack` | PIA OpenVPN password |
| `vault_cloudflare_api_token` | `reverse_proxy` | Cloudflare token (`Zone:Read`, `DNS:Edit` on `tuerolab.ca`) |
| `vault_cloudflare_tunnel_token` | `reverse_proxy` | Cloudflare Tunnel token for `cloudflared` |
| `vault_backup_push_token` | `service_backups` | Uptime Kuma push monitor token for backup alerts (optional) |
| `vault_homepage_plex_token` | Homepage | Persistent Plex owner `X-Plex-Token` (not a claim token) |
| `vault_plex_auto_languages_token` | Plex Auto Languages | Dedicated plex.tv device token; never the server's own token |
| `vault_homepage_jellyfin_token` | Homepage | Jellyfin API key for the widget |
| `vault_homepage_seer_token` | Homepage | Seerr API key for the widget |
| `vault_homepage_radarr_api_key` | Homepage | Radarr API key |
| `vault_homepage_sonarr_api_key` | Homepage | Sonarr API key |
| `vault_homepage_tautulli_api_key` | Homepage | Tautulli API key (**Settings › Web Interface**) |
| `vault_homepage_qbittorrent_password` | Homepage | qBittorrent Web UI password (user `tuero`) |
| `vault_homepage_truenas_password` | Homepage | TrueNAS `root` password for the widget |
| `vault_homepage_proxmox_keldagrim_api_token` | Homepage | Keldagrim API token secret for `api@pam!homepage` |
| `vault_homepage_proxmox_prifddinas_api_token` | Homepage | Prifddinas API token secret for `api@pam!homepage` |

!!! note
    `group_vars/all/vault.yml.example` does not list every variable above.
    Make sure the real Vault defines all of them before a full run; a missing
    `vault_homepage_*` variable fails the monitoring role.

## Create the Vault

Only on a fresh checkout, without overwriting an existing file:

```bash
cd ~/Documents/homelab-ansible
test ! -e group_vars/all/vault.yml \
  && cp group_vars/all/vault.yml.example group_vars/all/vault.yml \
  && ansible-vault encrypt group_vars/all/vault.yml
```

## Edit the Vault

```bash
cd ~/Documents/homelab-ansible
ansible-vault edit group_vars/all/vault.yml
```

Keep the Vault password, the Cloudflare token, and the repository recoverable
independently of the controller and the VMs.
