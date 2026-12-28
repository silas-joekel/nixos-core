# Modules

Hosts import public modules from `nixos-core.nixosModules`. `core` is required. The others are optional.

## `core`

Path: `modules/core/default.nix`

Baseline for every machine:

- flakes and `nix-command`
- weekly Nix garbage collection and store optimisation
- systemd-boot
- NetworkManager
- OpenSSH with password authentication off
- German locale and `Europe/Berlin`
- basic CLI tools

`core` also defines `allowedUnfreePackages`. Unfree packages are allowed only when their name is in that list. Optional modules append the unfree names they need.

## `gnome`

Path: `modules/desktop/gnome.nix`

First desktop target: GDM, GNOME, German keyboard layout, printing, Avahi, PipeWire, and a small set of GNOME tools.

The module keeps Files, Console, Text Editor, Calculator, Image Viewer, Document Viewer, Disk Usage Analyzer, System Monitor, Disks, Logs, and Passwords and Keys. It leaves out the extra GNOME apps such as Epiphany, Calendar, Contacts, Maps, Music, Weather, and Tour. The dock starts with Files, Console, and Text Editor.

Later desktop experiments should become additional modules, not changes to `core`.

## `common`

Path: `modules/common/default.nix`

Everyday desktop apps and the firewall openings those apps need.

## `web-dev`

Path: `modules/web-dev/default.nix`

Web development tools.

## `dev`

Path: `modules/dev/default.nix`

Shared development tools: Git LFS, Docker and Docker Compose, Node.js 22, pnpm, Nx, Java 21, Maven, Python, uv, mise, and pre-commit. Git itself stays in `core`.

The host flake adds the login user to the `docker` group. This module enables the Docker daemon and does not choose that user.

`nx` runs a project-local Nx binary when one is present. Otherwise it runs Nx through `pnpm dlx`.

## `gaming`

Path: `modules/gaming/default.nix`

Gaming tools and Steam.

## `virtualisation`

Path: `modules/virtualisation/default.nix`

Local virtual machines with KVM, libvirt, and virt-manager. The module enables the libvirt daemon, virt-manager, TPM emulation, and `virtiofsd` for shared folders. UEFI firmware comes from the QEMU package. It starts the default libvirt network and trusts `virbr0`.

The host flake adds the login user to the `libvirtd` group. This module enables the daemon and does not choose that user.

## Adding a module

1. Add `modules/<name>/default.nix` or another clear path under `modules/`.
2. Export it from `flake.nix` as `nixosModules.<name>`.
3. If it needs unfree packages, append their names to `allowedUnfreePackages`.
4. Document the module in this file.
5. Prove it on the VM lab host before merging to `main`.

Host-only modules stay in the private host repo and are not exported from this flake.
