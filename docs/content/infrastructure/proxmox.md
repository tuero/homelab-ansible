# Proxmox

This page covers the hypervisor layer. Guest configuration starts in
[Ansible](../ansible/index.md); recovery order is in
[Recovery](../operations/recovery.md).

| Host | Address | Web UI (Caddy) | Direct recovery | Hosts |
| --- | --- | --- | --- | --- |
| Keldagrim | `192.168.2.110` | `https://keldagrim.tuerolab.ca` | `https://192.168.2.110:8006` | Varrock (`101`) |
| Prifddinas | `192.168.2.210` | `https://prifddinas.tuerolab.ca` | `https://192.168.2.210:8006` | Lumbridge (`102`), Ardougne (`103`) |

| Host | CPU | Memory | GPU | Allocated to VMs |
| --- | --- | --- | --- | --- |
| Keldagrim | Intel Core i9-7960X (Skylake-X, 16C/32T) | 128 GiB DDR4 | RTX 3090 → Varrock | 28 of 32 threads, 112 of 128 GiB |
| Prifddinas | Intel Core i9-10900K (10C/20T) | 32 GiB DDR4 | GTX 1660 → Ardougne | 12 of 20 threads, 20 of 32 GiB |

The remaining memory on each host is headroom for Proxmox itself.

The Caddy routes work on the LAN and over Tailscale. Use the direct address
when Caddy or Ardougne is unavailable.

## Initial Setup

If the installer has display problems with an NVIDIA GPU, press ++e++ at the
boot menu and add `nomodeset` to the line containing `quiet`.

Installer values (Prifddinas shown; Keldagrim uses `keldagrim.tuerolab.ca` and
`192.168.2.110/24`):

| Installer field | Value |
| --- | --- |
| Hostname (FQDN) | `prifddinas.tuerolab.ca` |
| IP address (CIDR) | `192.168.2.210/24` |
| Gateway | `192.168.2.1` |
| DNS server | `192.168.2.1` |

Keep static host and VM addresses outside Bell's DHCP pool. The installer
hostname identifies the node; the AdGuard rewrite for the same name points to
Caddy for HTTPS access.

After installation, configure the Proxmox repositories and update from
**Node › Updates › Refresh › Upgrade**, rebooting when required. The
[Proxmox VE Helper-Scripts post-install script](https://community-scripts.org/scripts?q=pve+post+install&preview=post-pve-install)
has been used for this; it runs remote code, so review it first.

Enable the **QEMU Guest Agent** option on each VM. The Ansible `common` role
installs and starts `qemu-guest-agent` inside the guest.

## TrueNAS Storage

Both hosts use Proxmox storage ID `pve-compute`, a CIFS share on TrueNAS, for
cloud images and `vzdump` backups.

```bash
pvesm status
pvesm list pve-compute
```

To remove the storage, remove it from **Datacenter › Storage** first, then
confirm it is no longer mounted before deleting the empty mountpoint:

```bash
mountpoint /mnt/pve/pve-compute
rmdir /mnt/pve/pve-compute
```

## GPU Passthrough Host Setup

| Host | GPU | Guest | PCI IDs (graphics, audio) |
| --- | --- | --- | --- |
| Keldagrim | NVIDIA GeForce RTX 3090 | Varrock | `10de:2204`, `10de:1aef` |
| Prifddinas | NVIDIA GeForce GTX 1660 | Ardougne | read from `lspci -nn` |

Recheck the IDs after any hardware change. On each host:

1. Enable VT-d (Intel) or IOMMU (AMD) in the firmware.
2. Add the matching boot parameters to `GRUB_CMDLINE_LINUX_DEFAULT` in
   `/etc/default/grub`:

    ```text
    quiet intel_iommu=on iommu=pt
    quiet amd_iommu=on iommu=pt
    ```

3. Run `update-grub`.
4. Add the VFIO modules to `/etc/modules`:

    ```text
    vfio
    vfio_iommu_type1
    vfio_pci
    ```

5. Bind both GPU functions in `/etc/modprobe.d/vfio.conf` (RTX 3090 shown):

    ```text
    # Find IDs with: lspci -nn | grep -Ei 'VGA|3D|Display|Audio'
    options vfio-pci ids=10de:2204,10de:1aef
    ```

6. Blacklist only the host drivers that would claim the passthrough GPU, in
   `/etc/modprobe.d/blacklist-nvidia.conf`:

    ```text
    blacklist nouveau
    blacklist nvidia
    blacklist nvidiafb
    blacklist rivafb
    ```

    Do not blacklist unrelated GPU drivers unless that hardware is also being
    passed through.

7. Rebuild the initramfs and reboot:

    ```bash
    update-initramfs -u -k all
    reboot
    ```

8. Verify IOMMU, the device IDs, VFIO binding, and isolation:

    ```bash
    dmesg | grep -E 'DMAR|IOMMU'
    lspci -nn | grep -i nvidia
    lspci -nnk -d 10de:2204
    lspci -nnk -d 10de:1aef

    GROUP=$(basename "$(readlink /sys/bus/pci/devices/0000:65:00.0/iommu_group)")
    for device in /sys/kernel/iommu_groups/"$GROUP"/devices/*; do
      lspci -nn -s "${device##*/}"
    done
    ```

    Addresses such as `65:00.0` are hardware-specific. Both GPU functions must
    use `vfio-pci`, and their IOMMU group must not contain unrelated devices.

!!! tip "Audio function still claimed by `snd_hda_intel`"
    Add this line after the `options` line in `/etc/modprobe.d/vfio.conf`,
    rebuild the initramfs, and reboot:

    ```text
    softdep snd_hda_intel pre: vfio-pci
    ```

### Attach the GPU to the VM

In **VM › Hardware › Add › PCI Device**, select the GPU raw device, enable
**PCI Express** and **All Functions**, and leave **Primary GPU** disabled. Use
VM `101` on Keldagrim for Varrock and VM `103` on Prifddinas for Ardougne.

Once the VM is reachable, Ansible installs the guest driver: `nvidia_cuda` on
Varrock and `nvidia_container` on Ardougne. Neither configures host IOMMU or the
Proxmox PCI device.

## Ubuntu Cloud-Init Template

The template is Ubuntu 26.04, VM ID `9000`, named
`ubuntu-26.04-cloud-template`. Create a separate template for each Ubuntu
release, or restore the matching template backup (see
[Backups › Cloud-Init Template](../operations/backups.md#cloud-init-template)).
The template must exist on whichever host clones a VM.

Upload the Ubuntu cloud image to `pve-compute`, then locate it:

```bash
pvesm list pve-compute --content iso
pvesm path pve-compute:iso/resolute-server-cloudimg-amd64.img
```

Build the template:

```bash
VMID=9000
IMAGE=/mnt/pve/pve-compute/template/iso/resolute-server-cloudimg-amd64.img

qm create "$VMID" \
  --name ubuntu-26.04-cloud-template \
  --machine q35 \
  --bios ovmf \
  --cpu host \
  --cores 24 \
  --memory 65536 \
  --scsihw virtio-scsi-pci \
  --net0 virtio,bridge=vmbr0 \
  --agent enabled=1 \
  --onboot 1

qm set "$VMID" --efidisk0 local-lvm:0,efitype=4m,pre-enrolled-keys=0
qm set "$VMID" --scsi0 "local-lvm:0,import-from=${IMAGE},discard=on,ssd=1"
qm set "$VMID" --boot order=scsi0
qm disk resize "$VMID" scsi0 500G
qm set "$VMID" --ide2 local-lvm:cloudinit
qm set "$VMID" --serial0 socket --vga serial0
qm set "$VMID" --ciuser tuero
qm set "$VMID" --ipconfig0 ip=dhcp
```

Add the Ansible controller's SSH public key under the VM's Cloud-Init settings.
Do not start the template VM. Inspect and convert it:

```bash
qm config "$VMID"
qm cloudinit dump "$VMID" user
qm template "$VMID"
```

The large template resources are defaults only; set each clone's CPU, memory,
and disk explicitly.

## Create a VM

All three VMs are full clones of template `9000` on `local-lvm`.

| VM | Host | VM ID | vCPU | Memory | IP |
| --- | --- | ---: | ---: | ---: | --- |
| GPU / Varrock | Keldagrim | `101` | 28 | 112 GiB | `192.168.2.111` |
| Infra / Lumbridge | Prifddinas | `102` | 4 | 4 GiB | `192.168.2.211` |
| Services / Ardougne | Prifddinas | `103` | 8 | 16 GiB | `192.168.2.212` |

```bash
# GPU / Varrock (run on Keldagrim)
qm clone 9000 101 --name gpu-server --full 1 --storage local-lvm
qm set 101 --cores 28 --memory 114688
qm set 101 --ipconfig0 "ip=192.168.2.111/24,gw=192.168.2.1"

# Infra / Lumbridge (run on Prifddinas)
qm clone 9000 102 --name infra --full 1 --storage local-lvm
qm set 102 --cores 4 --memory 4096
qm set 102 --ipconfig0 "ip=192.168.2.211/24,gw=192.168.2.1"
qm set 102 --nameserver 192.168.2.1
# Lumbridge's NIC MAC is 02:24:11:3C:91:94.

# Services / Ardougne (run on Prifddinas)
qm clone 9000 103 --name services --full 1 --storage local-lvm
qm set 103 --cores 8 --memory 16384
qm set 103 --ipconfig0 "ip=192.168.2.212/24,gw=192.168.2.1"
```

DHCP reservations are an alternative to static Cloud-Init addresses, but they
must give the same addresses that `group_vars/all/network.yml` expects.

Start and verify each VM:

```bash
VMID=103
IP=192.168.2.212
qm start "$VMID"
ssh "tuero@$IP"
```

Then attach the GPU for Varrock and Ardougne, and continue with
[Provisioning](../ansible/provisioning.md).
