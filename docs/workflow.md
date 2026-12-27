# Workflow

## Change a shared module

1. Work in a local checkout of `nixos-core`.
2. Point the VM lab host at that checkout while testing (see below).
3. Rebuild the VM and check the change.
4. Restore the lab host to `github:silas-joekel/nixos-core`.
5. Open a pull request against public `nixos-core`.
6. After merge, run `nix flake update` in each affected private host repo and rebuild.

```bash
# in a private host repo, after core main moved
nix flake update
sudo nixos-rebuild switch --flake .#<hostname>
```

## Local core override for VM testing

Do not commit a machine-specific path. In the **lab host** flake only, temporarily replace the core input:

```nix
# Temporary, local testing only. Do not commit.
nixos-core.url = "path:/absolute/path/to/nixos-core";
```

Then:

```bash
sudo nixos-rebuild switch --flake .#<hostname>
```

When the VM looks right, set the input back to:

```nix
nixos-core.url = "github:silas-joekel/nixos-core";
```

A feature branch can be used the same way:

```nix
nixos-core.url = "github:silas-joekel/nixos-core/<branch>";
```

## Change one machine

Edit that machine's private host repo:

- enable or disable public modules
- add or edit host-only modules
- update user, hostname, disk, or hardware config

Then rebuild from that repo. Shared behavior still belongs in `nixos-core`.

## Install a new machine

1. Build or reuse the installer ISO from public core.
2. Boot the ISO and run the installer.
3. Choose hostname, passwords, disk, and optional modules. `core` is always enabled.
4. The installer creates a private `nixos-config-<hostname>` repo if it does not exist.
5. After first boot, continue from the cloned host repo on the machine.

## Reuse a hostname

If `nixos-config-<hostname>` already exists, the installer clones it instead of creating a new repo. The current intended result is:

- keep the existing private host repo
- regenerate hardware config for the current machine
- regenerate disk config for the current machine

The installer currently refreshes hardware config on reuse. Disk config regeneration is still a follow-up.

## What not to put in public core

Keep hardware inventories, disk identifiers, host-only modules, and other private setup details in the private host repo.
