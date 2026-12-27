# Vision

`nixos-core` is a public personal NixOS platform. It provides shared modules and one installer ISO. A machine installed from that ISO keeps its identity in a private `nixos-config-<hostname>` repository.

The public repository describes roles and boundaries. It does not keep a machine inventory.

## Goal

Make NixOS installs repeatable:

- one public module catalog
- one installer for every machine
- one private host repo per hostname
- shared changes proven on a VM before they land in core

A host flake selects the public modules that machine needs. Modules already group related programs, so a second profile layer is unnecessary.

## Boundaries

**Public `nixos-core`**

- shared modules
- installer ISO, scripts, and templates
- public documentation

**Private host repo**

- hostname, user, disk, and hardware config
- selected public modules
- host-only modules that must not be public

**VM lab host**

- one private VM is enough to try shared changes
- after the VM looks right, the change goes to `nixos-core` as a pull request
- after merge, affected hosts run `nix flake update`

## Near-term direction

- GNOME as the first desktop module
- optional disk encryption
- install-time module selection written into the generated host flake
- hostname reuse: reinstalling or replacing hardware with the same hostname reuses the existing private repo and regenerates hardware and disk config
- locked flake inputs, so hosts can take core increments with `nix flake update`
- private host-only modules for machine-specific setup

## Longer-term direction

- additional desktop modules, so other environments can be tried without changing `core`
- Home Manager for user-level config
- a secrets workflow for private host material

These later items are direction, not current behavior.
