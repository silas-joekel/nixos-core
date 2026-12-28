{ config, pkgs, ... }:

{
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      # Host-architecture emulation is enough for local VMs and stays smaller than full qemu.
      package = pkgs.qemu_kvm;
      swtpm.enable = true;
      vhostUserPackages = [ pkgs.virtiofsd ];
    };
  };

  programs.virt-manager.enable = true;

  # Guest traffic on the default libvirt bridge should reach the host services it needs.
  networking.firewall.trustedInterfaces = [ "virbr0" ];

  # libvirt leaves the default NAT network defined but inactive until it is started.
  systemd.services.libvirt-default-network = {
    description = "Start the default libvirt network";
    after = [ "libvirtd.service" ];
    requires = [ "libvirtd.service" ];
    wantedBy = [ "multi-user.target" ];
    path = [
      config.virtualisation.libvirtd.package
      pkgs.gnugrep
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      virsh net-autostart default
      active="$(virsh net-info default | grep -E '^Active:')"
      if [[ "$active" != *yes* ]]; then
        virsh net-start default
      fi
    '';
  };
}
