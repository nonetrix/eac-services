{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.easyanticheat-eos;

  authorizedUids =
    lib.filter (uid: uid != "")
    (map (name: toString config.users.users.${name}.uid) cfg.authorizedUsers);
in {
  options.services.easyanticheat-eos = {
    enable = lib.mkEnableOption "the Easy Anti-Cheat (Epic Online Services) systemd service";

    package = lib.mkOption {
      type = lib.types.package;
      description = ''
        Package providing `bin/easyanticheat_eos`. The flake's module sets this
        to its own build; override it only to point at a different one.
      '';
    };

    authorizedUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = lib.attrNames (lib.filterAttrs (_: user: user.isNormalUser) config.users.users);
      defaultText = lib.literalExpression "all normal users";
      description = ''
        Users allowed to launch protected games. EAC looks for one empty marker
        file per UID in /var/lib/easyanticheat_eos/authorizedusers, so these are
        written by tmpfiles.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # EAC re-runs its helper through the user manager and again as root. Without
    # nix-ld the FHS interpreter is missing and that re-run dies with 127 before
    # it can do anything.
    programs.nix-ld.enable = lib.mkDefault true;

    # The package is unfree because it wraps Epic's binary; it is built locally
    # from your own copy, so allow that one package instead of all unfree ones.
    nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "easyanticheat-eos";

    # The anti-cheat client connects to the abstract socket, systemd starts the
    # service, and it goes away when the game exits.
    systemd.sockets.easyanticheat_eos = {
      description = "Easy Anti-Cheat (Epic Online Services) socket";
      documentation = ["https://easy.ac"];
      wantedBy = ["sockets.target"];
      socketConfig.ListenSequentialPacket = "@easyanticheat_eos";
    };

    # Mirrors the unit Epic's own installer writes on a writable distro.
    systemd.services.easyanticheat_eos = {
      description = "Easy Anti-Cheat (Epic Online Services)";
      documentation = ["https://easy.ac"];
      requires = ["easyanticheat_eos.socket"];
      startLimitIntervalSec = 10;
      startLimitBurst = 20;

      serviceConfig = {
        ExecStart = "${cfg.package}/bin/easyanticheat_eos";
        Type = "notify";
        NotifyAccess = "main";
        NonBlocking = "yes";
        TimeoutStartSec = 10;
        # Without this the binary reads a no-argument run as a mistyped setup
        # command: it prints its usage and exits 1.
        Environment = ["EAC_MODE_SERVICE=1"];
      };
    };

    systemd.tmpfiles.rules = [
      # EAC's installer checks these paths to decide it still has to install
      # something; providing them is what keeps it from trying to escalate out
      # of the game's Proton sandbox (the "service installation failed with 13"
      # error).
      "d /usr/local/bin 0755 root root -"
      "L+ /usr/local/bin/easyanticheat_eos - - - - ${cfg.package}/bin/easyanticheat_eos"
      "d /var/lib/easyanticheat_eos 0755 root root -"
      "d /var/lib/easyanticheat_eos/authorizedusers 0755 root root -"
    ]
    ++ map (uid: "f /var/lib/easyanticheat_eos/authorizedusers/${uid} 0644 root root -") authorizedUids;
  };
}
