{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.easyanticheat-eos;

  # A pinned build if you have one; otherwise the helper Epic's own launcher
  # extracts, captured at runtime.
  binary =
    if cfg.package != null
    then "${cfg.package}/bin/easyanticheat_eos"
    else "${toString cfg.dataDir}/easyanticheat_eos";

  capture = pkgs.writeShellApplication {
    name = "easyanticheat-eos-capture";
    runtimeInputs = [pkgs.coreutils pkgs.systemd];
    text = lib.replaceStrings ["@dataDir@"] [(toString cfg.dataDir)] (builtins.readFile ../pkgs/capture.sh);
  };

  # Uids are resolved here rather than at eval time: users declared without an
  # explicit uid (as den and most NixOS configs do) have none until the system
  # assigns one, so a build-time lookup silently produces nothing.
  authorize = pkgs.writeShellApplication {
    name = "easyanticheat-eos-authorize";
    runtimeInputs = [pkgs.coreutils];
    text = ''
      install -d -m 0755 ${lib.escapeShellArg "${toString cfg.dataDir}/authorizedusers"}
    ''
    + lib.concatMapStringsSep "\n" (user: ''
      if uid=$(id -u ${lib.escapeShellArg user} 2>/dev/null); then
        : > ${lib.escapeShellArg "${toString cfg.dataDir}/authorizedusers"}/"$uid"
        chmod 0644 ${lib.escapeShellArg "${toString cfg.dataDir}/authorizedusers"}/"$uid"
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
      type = lib.types.nullOr lib.types.package;
      default = null;
      description = ''
        A pinned build to run instead of the captured helper. Leave it null —
        the default — and Epic's own launcher supplies the binary the first time
        a protected game launches; nothing has to be downloaded or copied by
        hand.
      '';
    };

    dataDir = lib.mkOption {
      type = lib.types.path;
      default = "/var/lib/easyanticheat_eos";
      description = ''
        Where the captured helper and the authorized-user markers live. This is
        the directory Epic's installer uses, so leave it alone unless it clashes.
      '';
    };

    authorizedUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = lib.attrNames (lib.filterAttrs (_: user: user.isNormalUser) config.users.users);
      defaultText = lib.literalExpression "all normal users";
      description = ''
        Users allowed to launch protected games. EAC looks for one empty marker
        file per UID in <dataDir>/authorizedusers; they are written at boot, when
        the uids actually exist.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # EAC re-runs its helper through the user manager and again as root. Without
    # nix-ld the FHS interpreter is missing and that re-run dies with 127 before
    # it can do anything.
    programs.nix-ld.enable = lib.mkDefault true;

    # Epic's helper is unfree. This is the list option on purpose: a module
    # setting allowUnfreePredicate takes the same key a host (den's unfree
    # battery, for one) already uses, and the two shadow each other, silently
    # blocking every unrelated unfree package. nixpkgs allows a package if it
    # is in this list *or* matches the host's predicate, so the two compose.
    nixpkgs.config.allowUnfreePackages = ["easyanticheat-eos"];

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
      # EAC's installer checks these paths to decide it still has to install
      # something; providing them is what keeps it from trying to escalate out
      # of the game's Proton sandbox (the "service installation failed with 13"
      # error).
      "d /usr/local/bin 0755 root root -"
      "L+ /usr/local/bin/easyanticheat_eos - - - - ${binary}"
      "d ${toString cfg.dataDir} 0755 root root -"
      "d ${toString cfg.dataDir}/authorizedusers 0755 root root -"
    ];

    # The game drops the helper under /tmp on every launch; grab it there so the
    # service installs itself instead of Epic's installer failing with 13.
    systemd.paths.easyanticheat-eos-capture = lib.mkIf (cfg.package == null) {
      description = "Watch for Epic's Easy Anti-Cheat helper appearing under /tmp";
      wantedBy = ["multi-user.target"];
      pathConfig.PathExistsGlob = "/tmp/EasyAntiCheat_EOS_Setup.*";
    };

    systemd.services.easyanticheat-eos-capture = lib.mkIf (cfg.package == null) {
      description = "Capture Epic's Easy Anti-Cheat helper from a game launch";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${capture}/bin/easyanticheat-eos-capture";
      };
    };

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
