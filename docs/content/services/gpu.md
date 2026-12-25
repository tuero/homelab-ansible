# GPU VM (Varrock)

Varrock (`192.168.2.111`, VM `101` on Keldagrim) is the CUDA development
machine, with an RTX 3090 passed through. The full play installs development
tools, mounts TrueNAS storage, installs project sync commands and the GitHub SSH
identity, installs the NVIDIA driver and CUDA, configures JupyterLab, and sets
up personal tooling.

```bash
./run.sh --limit gpu_servers
ssh tuero@varrock.tuerolab.ca nvidia-smi
```

X11 forwarding is enabled on Varrock only (`enable_x11_forwarding: true`).

## Development Tools (`dev`)

| Tool | Source |
| --- | --- |
| Build essentials, GDB, X11/Wayland/GL dev headers, `ripgrep`, `lazygit`, Node.js | Ubuntu packages (`gpu_dev_packages`) |
| Rust | `rustup` for user `tuero` |
| CMake, Neovim | Snaps (Ubuntu's `cmake` package is removed) |
| LLVM `clang`, `clang-format`, `clangd`, `clang-tidy` | `apt.llvm.org`, major `llvm_version`; `/usr/local/bin/clang-format` links to it |
| `tree-sitter` CLI | `cargo install --locked` |
| Miniconda | `~/miniconda3`, initialized for bash |
| GCC | Built from the release tarball, installed side-by-side |

### Side-by-side GCC

GCC `gcc_version` (16.2.0) is built from source into `/usr/local` with the
suffix `-16.2` and does **not** replace Ubuntu's `/usr/bin/gcc`. CUDA 13.5
supports host compilers through GCC 16, so both work with `nvcc`. It uses
Ubuntu's GCC unless given another one, such as with `-ccbin g++-16.2` or
`-DCMAKE_CUDA_HOST_COMPILER=g++-16.2` in CMake. The role:

- configures with `--disable-multilib --enable-languages=c,c++,fortran
  --disable-bootstrap`;
- registers `/usr/local/lib64` with the dynamic linker;
- exports `CC`, `CXX`, and `FC` pointing to `gcc-16.2`, `g++-16.2`, and
  `gfortran-16.2` in `~/.bashrc`.

It rebuilds only when `/usr/local/bin/gcc-16.2 -dumpfullversion` differs from
`gcc_version`.

## NVIDIA Driver and CUDA (`nvidia`, `cuda`)

The `nvidia_cuda` role installs the `nvidia_driver_branch` driver
(`nvidia-driver-620-open`) with Ubuntu's prebuilt kernel modules, reboots when
the driver changes or a reboot is pending, verifies `nvidia-smi`, fails if the
driver does not support the pinned CUDA toolkit version, adds NVIDIA's CUDA
repository for the Ubuntu release (`cuda_distro_map`), installs the pinned CUDA toolkit, adds
`/usr/local/cuda/bin` and `lib64` to `/etc/profile.d/cuda.sh`, points
`/usr/local/cuda` at the pinned toolkit, and verifies that `nvcc` matches it.

To move to a new CUDA release, follow
[Updating CUDA on Varrock](../ansible/updating-pins.md#updating-cuda-on-varrock).

Supporting a new Ubuntu release requires adding it to `cuda_distro_map` after
confirming the CUDA toolkit supports it.

## JupyterLab (`jupyter`)

JupyterLab runs as the `jupyterlab` systemd service from a dedicated Conda
environment (`~/miniconda3/envs/jupyterlab`) with pinned Python, JupyterLab,
and ipykernel versions from conda-forge. It listens on all interfaces on port
`8888`, serves from `/home/tuero`, and authenticates with
`vault_jupyter_password_hash`.

- Through Caddy: `https://jupyter.tuerolab.ca`
- Direct: `http://192.168.2.111:8888`

Deploy the DNS rewrite and proxy route with:

```bash
./run.sh --limit infra_servers --tags adguard
./run.sh --limit services_servers --tags proxy
```

To add a Conda environment as a Jupyter kernel:

```bash
conda create -n research python=3.12
conda activate research
conda install ipykernel pytorch numpy scipy
python -m ipykernel install --user --name research --display-name "Python (research)"
```

## Project Workspace Sync (`projects`) {#project-workspace-sync}

TrueNAS holds the canonical, snapshot-protected copy of each project at
`/mnt/projects/<project>`. Work locally on Varrock in `~/projects/<project>` so
builds do not run over SMB or fill TrueNAS with generated artifacts. Create the
TrueNAS `projects` share before deploying:

```bash
./run.sh --limit gpu_servers --tags storage,projects
```

The directional commands preview by default; append `--apply` after reviewing
the itemized `rsync` output:

```bash
# Start work from the canonical TrueNAS copy.
project-pull name
project-pull name --apply

# Save local work back to the canonical TrueNAS copy.
project-push name
project-push name --apply
```

- Normal files and `.git` directories are copied. `project_sync_excludes` skips
  `.cache/`, `build/`, `build-*/`, `cmake-build-*/`, `out/`, and `*.a`, `*.d`,
  `*.o`, `*.so`.
- Both directions use `--delete-delay`: an applied run makes the destination
  match the source.
- The commands do not resolve conflicts. Do not edit one project in more than
  one place between a pull and a push.

**Permissions and symlinks.** The SMB mount does not preserve POSIX ownership or
mode bits. Git history and Git's executable-bit metadata survive because `.git`
is copied, but restored files may lose their executable mode. For ordinary
source projects, set `git config core.filemode false` locally. Restore
executable scripts from a committed revision, or `chmod +x` and commit, when it
matters.

The projects mount uses CIFS `mfsymlinks`, so symlinks are preserved unless
their path matches an exclusion. A project-root `compile_commands.json` symlink
is synchronized, but its target under an excluded build directory is not; the
link dangles until the local build recreates it. Test repositories that depend
on symlinks before relying on SMB as their recovery path.

If imported files cannot be changed or deleted while newly created ones can,
repair server-side ownership as described in
[TrueNAS › Users and Permissions](../infrastructure/truenas.md#users-and-permissions).

## GitHub SSH (`github`)

Varrock uses a persistent SSH identity from the Vault
(`vault_github_private_key` / `vault_github_public_key`) at
`~/.ssh/github_ed25519`, with an `~/.ssh/config` block for `github.com` and
GitHub's published ED25519 host key in `known_hosts`.

## Post-Install (`post`)

- Global Git identity and `init.defaultBranch master`
- GDB init file at `~/.config/gdb/gdbinit`
- Neovim configuration cloned to `~/.config/nvim`
- Dotfiles cloned to `~/dotfiles`; `~/.config/clangd/config.yaml` links to
  `~/dotfiles/.clangd`
- `tmux` mouse support
- `vcpkg` cloned and bootstrapped at `~/vcpkg` with `VCPKG_ROOT` exported
- OpenCode and the `opencode-codex-usage` plugin
