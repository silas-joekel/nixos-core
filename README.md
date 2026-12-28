# nixos-core

Public NixOS platform: shared modules plus one installer ISO.

Each machine keeps its identity in a **private** host repository named `nixos-config-<hostname>`. This repository stays public and generic. Host hardware, disk IDs, users, and host-only modules belong in those private repos.

## What lives here

- `modules/` — reusable NixOS modules exported by the flake
- `iso/` — graphical installer ISO, install backend, and host templates
- `flake.nix` — module exports and `packages.x86_64-linux.installer`

Current modules:

| Flake output | Path | Role |
|---|---|---|
| `nixosModules.core` | `modules/core` | Baseline system: flakes, bootloader, locale, SSH, Nix GC |
| `nixosModules.gnome` | `modules/desktop/gnome.nix` | GNOME desktop, printing, PipeWire |
| `nixosModules.common` | `modules/common` | Everyday desktop apps |
| `nixosModules.web-dev` | `modules/web-dev` | Web development tools |
| `nixosModules.dev` | `modules/dev` | Shared development tools |
| `nixosModules.gaming` | `modules/gaming` | Gaming tools |
| `nixosModules.virtualisation` | `modules/virtualisation` | Local virtual machines |

A host flake imports `core` plus whichever optional modules that machine needs. Extra modules that must stay private live in the host repo, not here.

## Build the installer

Booting the ISO opens a graphical installer. On a NixOS machine with flakes enabled:

```bash
nix build .#installer
```

If `flake.lock` is missing, create it first:

```bash
nix flake lock
```

## Workflow in brief

1. Try shared changes on the VM lab host first.
2. Open a pull request against this repository.
3. After merge, run `nix flake update` in each affected private host repo and rebuild.

See [VISION.md](VISION.md), [docs/architecture.md](docs/architecture.md), [docs/workflow.md](docs/workflow.md), and [docs/modules.md](docs/modules.md). Coding agents should follow [AGENTS.md](AGENTS.md).
