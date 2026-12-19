# Infrastructure

The hypervisor and storage layers sit below Ansible. Nothing on these pages is
automated by the repository; they are the prerequisites that must exist before
`./run.sh` can configure the guests.

- [Proxmox](proxmox.md): host installation, `pve-compute` storage, GPU
  passthrough, the Ubuntu Cloud-Init template, and VM creation.
- [TrueNAS](truenas.md): shares, permissions, and the SMB dependencies that
  Ansible expects.

## Prerequisites Checklist

Before running Ansible against a VM:

- [ ] The Proxmox host is installed and has `pve-compute` attached.
- [ ] Template `9000` exists on the host that will clone the VM.
- [ ] The VM exists with the static address from [Inventory](../architecture/inventory.md).
- [ ] Cloud-Init created user `tuero` with the controller's SSH key.
- [ ] For Varrock and Ardougne, the GPU is passed through to the VM.
- [ ] The TrueNAS shares the VM mounts exist and accept the `tuero` SMB user.
