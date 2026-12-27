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

Later desktop experiments should become additional modules, not changes to `core`.

## `common`

Path: `modules/common/default.nix`

Everyday desktop apps and the firewall openings those apps need.

## `web-dev`

Path: `modules/web-dev/default.nix`

Web development tools.

## `gaming`

Path: `modules/gaming/default.nix`

Gaming tools and Steam.

## Adding a module

1. Add `modules/<name>/default.nix` or another clear path under `modules/`.
2. Export it from `flake.nix` as `nixosModules.<name>`.
3. If it needs unfree packages, append their names to `allowedUnfreePackages`.
4. Document the module in this file.
5. Prove it on the VM lab host before merging to `main`.

Host-only modules stay in the private host repo and are not exported from this flake.
