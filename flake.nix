{
  description = "Easy Anti-Cheat (Epic Online Services) systemd service for NixOS";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Where your own copy of Epic's EasyAntiCheat_EOS_Setup lives. Epic does
    # not offer a public download for the Linux helper, so you supply the file
    # the game drops on your machine; it is gitignored and never redistributed.
    eac-src = {
      url = "path:./vendor/eac";
      flake = false;
    };
  };

  outputs = {
    self,
    nixpkgs,
    eac-src,
  }: let
    meta = builtins.fromJSON (builtins.readFile ./version.json);

    localFile = "${eac-src}/EasyAntiCheat_EOS_Setup";

    # Either fetch from a pinned URL (set "url" in version.json) or take the
    # local copy. No fallback: with no source the build stops with instructions
    # instead of shipping a stub.
    mkSource = pkgs:
      if meta.url != null
      then
        if meta.sha256 == null
        then throw "easyanticheat-eos: version.json sets \"url\" without \"sha256\""
        else pkgs.fetchurl {url = meta.url; hash = meta.sha256;}
      else if !builtins.pathExists localFile
      then throw ''
        easyanticheat-eos: no EasyAntiCheat_EOS_Setup in the eac-src input
        (${localFile}).

        Epic ships the helper inside the game instead of at a public URL, so
        you supply your own copy (~3.8 MB ELF, written to
        /tmp/EasyAntiCheat_EOS_Setup.*/ during a launch attempt). Put it in a
        plain directory and point the input at that directory:

          nixos-rebuild switch --flake . \
            --override-input easyanticheat-eos/eac-src path:$HOME/.local/share/eac

        or declare it in your own flake and follow it here:

          inputs.eac-src = { url = "path:/home/YOU/.local/share/eac"; flake = false; };
          inputs.easyanticheat-eos.inputs.eac-src.follows = "eac-src";

        Keep that directory outside a git repository: Nix filters path inputs
        through .gitignore, so an ignored file inside this checkout never
        reaches the build. See README.md.
      ''
      else builtins.path {path = localFile; name = "EasyAntiCheat_EOS_Setup";};

    mkPackage = pkgs:
      pkgs.callPackage ./pkgs/easyanticheat-eos.nix {
        inherit (meta) version;
        src = mkSource pkgs;
        # fetchurl already checked the pin; a local file is checked in the build,
        # which compares hex against sha256sum.
        expectedHash =
          if meta.url != null || meta.sha256 == null
          then null
          else builtins.convertHash {hash = meta.sha256; toHashFormat = "base16";};
      };

    systems = ["x86_64-linux"];

    # Epic's helper carries an unfree license; it is downloaded by you, never
    # redistributed here. Allow exactly this package, not unfree as a whole.
    pkgsFor = system:
      import nixpkgs {
        inherit system;
        config.allowUnfreePredicate = pkg: nixpkgs.lib.getName pkg == "easyanticheat-eos";
      };
  in {
    packages = nixpkgs.lib.genAttrs systems (system: {
      default = mkPackage (pkgsFor system);
      easyanticheat-eos = mkPackage (pkgsFor system);
    });

    overlays.default = final: _prev: {
      easyanticheat-eos = mkPackage final;
    };

    # No package is set, so enabling the module is all it takes: the helper is
    # captured from Epic's own launcher at runtime. Point
    # services.easyanticheat-eos.package at packages.<system>.default (or the
    # overlay's pkgs.easyanticheat-eos) to pin a build instead.
    nixosModules.default = ./modules/easyanticheat-eos.nix;

    nixosModules.easyanticheat-eos = self.nixosModules.default;

    formatter = nixpkgs.lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.alejandra);
  };
}
