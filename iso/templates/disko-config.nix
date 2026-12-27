# Expects:
#   device   - target disk, e.g. /dev/nvme0n1
#   password - LUKS password file path, or null to prompt at boot
#   encrypt  - true for EFI + LUKS + Btrfs, false for EFI + Btrfs
{ device, password, encrypt ? true, ... }:
let
  btrfsRoot = {
    type = "btrfs";
    extraArgs = [ "-f" ];
    subvolumes = {
      "/root" = { mountpoint = "/"; mountOptions = [ "compress=zstd" "noatime" ]; };
      "/home" = { mountpoint = "/home"; mountOptions = [ "compress=zstd" "noatime" ]; };
      "/nix" = { mountpoint = "/nix"; mountOptions = [ "compress=zstd" "noatime" ]; };
    };
  };
in
{
  disko.devices = {
    disk.main = {
      inherit device;
      type = "disk";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            size = "512M";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
            };
          };
        } // (
          if encrypt then {
            luks = {
              size = "100%";
              content = {
                type = "luks";
                name = "crypted";
                passwordFile = if (builtins.isString password) then password else null;
                settings.allowDiscards = true;
                content = btrfsRoot;
              };
            };
          } else {
            root = {
              size = "100%";
              content = btrfsRoot;
            };
          }
        );
      };
    };
  };
}
