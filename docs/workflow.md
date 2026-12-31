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
2. Boot the ISO. The graphical installer opens full screen. If more than one display is connected, the installer uses the built-in screen and turns the other displays off.
3. Choose hostname, passwords, disk, encryption, and optional modules. `core` is always enabled. The disk list shows the device, size, model, and the system already on the disk when that can be read. Encrypted disks are listed as encrypted.
4. Choose GitHub, GitLab, Bitbucket, or Local. The installer creates a private `nixos-config-<hostname>` repo if it does not exist. GitHub repos can be created during install. GitLab and Bitbucket need the empty private repo to exist first. For GitLab and Bitbucket, the SSH screen shows a QR code of the public key. Bitbucket also shows a QR code for the SSH keys settings page. Scan those from a phone that is logged into the Git account, then paste the key. Local keeps the host repo only on the installed machine and skips Git authentication. A Local repo is not restored after the disk is wiped.
5. The generated host repo includes `flake.lock`.
6. After first boot, continue from the host repo on the machine.

A plain recovery shell stays available on another virtual terminal.

## Reuse a hostname

If `nixos-config-<hostname>` already exists, GitHub, GitLab, and Bitbucket clone it after Git authentication. Local reuses a host repo that is already on the installer. The module screen starts with the public modules that repo already enables. The user can still change that selection.

On reuse the installer:

- keeps the existing private host repo, including host-only modules
- regenerates hardware config for the current machine
- regenerates disk config for the current disk and encryption choice
- updates only the public module lines to match the final selection
- refreshes `flake.lock`

## What not to put in public core

Keep hardware inventories, disk identifiers, host-only modules, and other private setup details in the private host repo.
