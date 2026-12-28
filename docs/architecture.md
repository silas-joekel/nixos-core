# Architecture

Three layers. Public core stays generic. Private host repos hold machine identity.

```text
nixos-core (public)
  modules/          shared NixOS modules
  iso/              installer ISO, scripts, templates
  flake.nix         nixosModules + installer package

nixos-config-<hostname> (private)
  flake.nix         host flake, selected modules, optional host-only modules
  hardware-configuration.nix
  disko-config.nix
```

## Public core

`flake.nix` exports:

- `nixosModules.core`
- `nixosModules.gnome`
- `nixosModules.common`
- `nixosModules.web-dev`
- `nixosModules.dev`
- `nixosModules.gaming`
- `nixosModules.virtualisation`
- `nixosModules.default` (core)
- `packages.x86_64-linux.installer`

`core` is the baseline every host imports. Other public modules are optional and chosen per machine.

The installer ISO includes `modules/core`, `iso/default.nix`, and the templates in `iso/templates/`. Booting the ISO starts a graphical wizard. The install backend in `iso/setup.sh` creates or clones `nixos-config-<hostname>`. GitHub, GitLab, and Bitbucket keep that repo private on the Git host. GitLab and Bitbucket show a QR code of the generated public key so it can be added from a phone. Local keeps it only on the installed machine. Disk encryption is optional. A generated host repo receives a `flake.lock` during install.

## Private host repo

A host flake:

- pins `nixpkgs`, `disko`, and `nixos-core`
- imports Disko, hardware config, `nixos-core.nixosModules.core`, and the selected public modules
- defines the user and hostname
- may import extra modules from the same private repo

Host-only modules live in the private host repo and are not public.

## Hostname identity

The hostname names the private repo. Reinstalling or replacing hardware with the same hostname reuses that repo. The installer preselects the public modules already enabled there. Hardware and disk config are regenerated for the current machine. Host-only setup stays with the hostname.

## VM lab

One VM host is enough. Shared module work is tried there before it is proposed to public core. The lab host is still a private host repo; it is not part of this public repository.
