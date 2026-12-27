# Agent guide

This repository is **public**. Keep it generic.

## Do

- Change shared modules, the installer, templates, and public docs here.
- Put machine identity in the private host repo: hostname, user, disk, hardware, selected modules, host-only modules.
- Prove shared changes on the VM lab host before opening a core pull request.
- After a core merge, hosts take the increment with `nix flake update`.
- Follow [docs/architecture.md](docs/architecture.md), [docs/workflow.md](docs/workflow.md), and [docs/modules.md](docs/modules.md).

## Do not

- Add a machine inventory, serials, disk IDs, IP addresses, passwords, or private host file contents.
- Copy hardware configs or host-only modules from a private repo into this one.
- Document specific machines or other private setup details.
- Treat leftover installer-test host repos as part of the public platform.

## Where changes belong

| Change | Repository |
|---|---|
| New shared package, service, or module | `nixos-core` |
| Installer, Disko template, host flake template | `nixos-core` |
| Enable or disable a public module on one machine | private host repo |
| Host-only module | private host repo |
| Hardware or disk layout for one machine | private host repo |

## Evaluation

This repo has no `nixosConfigurations`. Evaluate modules through a private host flake.

Useful commands on a NixOS host or lab VM:

```bash
# public core
nix flake lock          # if flake.lock is missing
nix flake show
nix build .#installer

# private host repo
nix flake update
sudo nixos-rebuild switch --flake .#<hostname>
```

Do not commit a local `path:` override of `nixos-core` in a host repo. Use that only while testing, then point the host back at `github:silas-joekel/nixos-core`.

## Known caveats

Documented so they are not papered over by accident. Fix them in a dedicated change, not as a side effect of unrelated work.

- No `system.stateVersion` in core or the host template
- Installer still has placeholder default passwords in `iso/setup.sh`
- The ISO imports `modules/core`, which enables SSH with password authentication off
- Disk encryption is currently mandatory in the Disko template
- The host template leaves optional modules commented out instead of recording install-time selection
- Same-hostname reuse currently refreshes hardware config, not disk config
- `flake.lock` may be missing until someone runs `nix flake lock` on a Nix machine
