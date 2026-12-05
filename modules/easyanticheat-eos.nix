{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.easyanticheat-eos;
  binary = "${cfg.package}/bin/easyanticheat_eos";

  # Epic's binary hardcodes this directory and refuses clients without a marker
  # file named after their uid.
  dataDir = "/var/lib/easyanticheat_eos";

  # Uids are resolved at runtime: users declared without an explicit uid have
  # none until the system assigns one, so a build-time lookup finds nothing.
  authorize = pkgs.writeShellApplication {
    name = "easyanticheat-eos-authorize";
    runtimeInputs = [pkgs.coreutils];
    text = ''
      install -d -m 0755 ${lib.escapeShellArg "${dataDir}/authorizedusers"}
    ''
    + lib.concatMapStringsSep "\n" (user: ''
      if uid=$(id -u ${lib.escapeShellArg user} 2>/dev/null); then
        : > ${lib.escapeShellArg "${dataDir}/authorizedusers"}/"$uid"
        chmod 0644 ${lib.escapeShellArg "${dataDir}/authorizedusers"}/"$uid"
        echo "authorized ${user} ($uid)"
      else
        echo "no such user: ${user}" >&2
      fi
    '') cfg.authorizedUsers;
  };
in {
  options.services.easyanticheat-eos = {
    enable = lib.mkEnableOption "the Easy Anti-Cheat (Epic Online Services) systemd service";

    package = lib.mkOption {
      type = lib.types.package;
      description = ''
        The Easy Anti-Cheat service binary. `nixosModules.default` sets this to
        its own pinned download, so enabling the module is normally enough.
      '';
    };

    authorizedUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = lib.attrNames (lib.filterAttrs (_: user: user.isNormalUser) config.users.users);
      defaultText = lib.literalExpression "all normal users";
      description = ''
        Users allowed to launch protected games. One empty marker file per uid is
        written to <filename>${dataDir}/authorizedusers</filename> at boot.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # EAC re-runs its helper through the user manager and again as root; without
    # nix-ld that re-run cannot find its FHS interpreter and dies with 127.
    programs.nix-ld.enable = lib.mkDefault true;

    # nixpkgs.config is deliberately untouched: allowing the unfree package is
    # the host's decision, and any key set here would shadow the host's own.

    # The client connects to the abstract socket, systemd starts the service, and
    # it exits when the game does. The trigger limit is raised well above the
    # default so that a few failed starts cannot wedge the socket (systemd keeps
    # it in trigger-limit-hit and refuses connections until it is reset).
    systemd.sockets.easyanticheat_eos = {
      description = "Easy Anti-Cheat (Epic Online Services) socket";
      documentation = ["https://easy.ac"];
      wantedBy = ["sockets.target"];
      socketConfig = {
        ListenSequentialPacket = "@easyanticheat_eos";
        TriggerLimitIntervalSec = 10;
        TriggerLimitBurst = 100;
      };
    };

    # Mirrors the unit Epic's installer writes on a writable distro. It runs as
    # root with no sandboxing on purpose: EAC inspects the whole system, so
    # ProtectSystem/RestrictAddressFamilies would break it.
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
        # Without this the binary treats a no-argument run as a mistyped setup
        # command and exits 1.
        Environment = ["EAC_MODE_SERVICE=1"];
      };
    };

    systemd.tmpfiles.rules = [
      # Epic's launcher checks this path to decide whether the service exists;
      # writing it ourselves is what stops it running its own installer. A link
      # is enough, but if a launcher update ever hashes the file itself, copy it
      # ("C+") instead.
      "d /usr/local/bin 0755 root root -"
      "L+ /usr/local/bin/easyanticheat_eos - - - - ${binary}"
      "d ${dataDir} 0755 root root -"
      "d ${dataDir}/authorizedusers 0755 root root -"
    ];

    # Hyphenated, unlike the units above: those two names are Epic's and must
    # match the socket the client connects to.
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
