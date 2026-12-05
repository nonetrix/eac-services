{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.easyanticheat-eos;
  binary = "${cfg.package}/bin/easyanticheat_eos";

  # Uids are resolved here rather than at eval time: users declared without an
  # explicit uid (as den and most NixOS configs do) have none until the system
  # assigns one, so a build-time lookup silently produces nothing.
  authorize = pkgs.writeShellApplication {
    name = "easyanticheat-eos-authorize";
    runtimeInputs = [pkgs.coreutils];
    text = ''
      install -d -m 0755 ${lib.escapeShellArg "${toString dataDir}/authorizedusers"}
    ''
    + lib.concatMapStringsSep "\n" (user: ''
      if uid=$(id -u ${lib.escapeShellArg user} 2>/dev/null); then
        : > ${lib.escapeShellArg "${toString dataDir}/authorizedusers"}/"$uid"
        chmod 0644 ${lib.escapeShellArg "${toString dataDir}/authorizedusers"}/"$uid"
        echo "authorized ${user} ($uid)"
      else
        echo "no such user: ${user}" >&2
      fi
    '') cfg.authorizedUsers;
  };

  # Epic's binary hardcodes this path: it looks for one marker file per
  # authorized uid before it lets a client use the service.
  dataDir = "/var/lib/easyanticheat_eos";
in {
  options.services.easyanticheat-eos = {
    enable = lib.mkEnableOption "the Easy Anti-Cheat (Epic Online Services) systemd service";

    package = lib.mkOption {
      type = lib.types.package;
      description = ''
        The Easy Anti-Cheat service binary. The flake's
        `nixosModules.default` sets this to its own pinned download, so enabling
        the module is normally enough.
      '';
    };

    authorizedUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = lib.attrNames (lib.filterAttrs (_: user: user.isNormalUser) config.users.users);
      defaultText = lib.literalExpression "all normal users";
      description = ''
        Users allowed to launch protected games. EAC looks for one empty marker
        file per UID in <literal>/var/lib/easyanticheat_eos/authorizedusers</literal>;
        they are written at boot, when the uids actually exist.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # EAC re-runs its helper through the user manager and again as root. Without
    # nix-ld the FHS interpreter is missing and that re-run dies with 127 before
    # it can do anything.
    programs.nix-ld.enable = lib.mkDefault true;

    # No nixpkgs.config here, on purpose. Allowing an unfree package is the
    # host's call, not a module's, and any key this set could shadow the host's
    # own (nixpkgs.config merges per key). Allowlist "easyanticheat-eos" on the
    # host through allowUnfree or allowUnfreePackages.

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
        ExecStart = binary;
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
      # Epic's launcher looks for the service here and only then stops trying to
      # install one of its own (which cannot work on NixOS: it wants to write
      # /usr/lib/systemd/system and fails).
      "d /usr/local/bin 0755 root root -"
      "L+ /usr/local/bin/easyanticheat_eos - - - - ${binary}"
      "d ${dataDir} 0755 root root -"
      "d ${dataDir}/authorizedusers 0755 root root -"
    ];

    systemd.services.easyanticheat-eos-authorize = {
      description = "Authorize users for Easy Anti-Cheat (Epic Online Services)";
      wantedBy = ["multi-user.target"];
      before = ["easyanticheat_eos.service"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${authorize}/bin/easyanticheat-eos-authorize";
      };
    };
  };
}
