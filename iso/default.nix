{ pkgs, lib, ... }:

let
  pythonEnv = pkgs.python3.withPackages (ps: [ ps.pygobject3 ]);
  installBackend = pkgs.writeShellApplication {
    name = "install-backend";
    runtimeInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.git
      pkgs.gh
      pkgs.openssh
      pkgs.util-linux
      pkgs.gnugrep
      pkgs.gnused
      pkgs.gawk
      pkgs.hivex
      pkgs.ntfs3g
      pkgs.disko
      pkgs.nix
      pkgs.nixos-install-tools
      pkgs.iputils
      pkgs.networkmanager
    ];
    text = builtins.readFile ./setup.sh;
  };
  installerSession = pkgs.writeShellApplication {
    name = "installer-session";
    runtimeInputs = [
      pkgs.wlr-randr
      installerWizard
    ];
    text = builtins.readFile ./installer-session.sh;
  };
  installerWizard = pkgs.stdenv.mkDerivation {
    pname = "installer-wizard";
    version = "1";
    src = ./installer;
    nativeBuildInputs = [
      pkgs.makeWrapper
      pkgs.wrapGAppsHook4
      pkgs.gobject-introspection
    ];
    buildInputs = [
      pkgs.gtk4
      pkgs.adwaita-icon-theme
      pkgs.gsettings-desktop-schemas
    ];
    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin $out/share/installer-wizard
      cp wizard.py style.css $out/share/installer-wizard/
      makeWrapper ${pythonEnv}/bin/python3 $out/bin/installer-wizard \
        --add-flags "$out/share/installer-wizard/wizard.py" \
        --prefix PATH : ${lib.makeBinPath [ installBackend pkgs.foot pkgs.networkmanager pkgs.gh pkgs.git pkgs.openssh pkgs.fontconfig pkgs.qrencode ]} \
        --set INSTALL_BACKEND "${installBackend}/bin/install-backend" \
        --set FONTCONFIG_FILE "${pkgs.fontconfig.out}/etc/fonts/fonts.conf"
      runHook postInstall
    '';
  };
in
{
  environment.etc = {
    "nixos/templates/disko-config.nix".source = ./templates/disko-config.nix;
    "nixos/templates/host-flake.nix".source = ./templates/host-flake.nix;
  };

  environment.systemPackages = [
    installBackend
    installerWizard
    pkgs.git
    pkgs.gh
    pkgs.disko
    pkgs.foot
    pkgs.networkmanager
    pkgs.cage
    pkgs.wlr-randr
    pkgs.fontconfig
  ];

  networking.networkmanager.enable = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  console.keyMap = "de";
  environment.sessionVariables.XKB_DEFAULT_LAYOUT = "de";

  fonts.packages = [
    pkgs.dejavu_fonts
    pkgs.noto-fonts
  ];

  programs.dconf.enable = true;
  hardware.graphics.enable = true;

  services.cage = {
    enable = true;
    user = "nixos";
    program = "${installerSession}/bin/installer-session";
    extraArguments = [ "-s" ];
    environment = {
      XKB_DEFAULT_LAYOUT = "de";
      GDK_BACKEND = "wayland";
      WLR_NO_HARDWARE_CURSORS = "1";
      WLR_RENDERER = "pixman";
    };
  };

  # Recovery shell on the other virtual terminals. TTY1 is the kiosk.
  services.getty.autologinUser = "nixos";
  boot.kernelParams = [ "console=tty0" "console=ttyS0,115200n8" ];
}
