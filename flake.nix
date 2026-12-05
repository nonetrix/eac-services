{
  description = "Easy Anti-Cheat (Epic Online Services) systemd service for NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {
    self,
    nixpkgs,
  }: let
    meta = builtins.fromJSON (builtins.readFile ./version.json);

    # Epic's own service endpoint: the file is both the self-installer and the
    # systemd service. It is downloaded here, never redistributed.
    mkPackage = pkgs:
      pkgs.callPackage ./pkgs/easyanticheat-eos.nix {
        inherit (meta) version;
        src = pkgs.fetchurl {
          inherit (meta) url;
          hash = meta.sha256;
        };
      };

    systems = ["x86_64-linux"];

    # Epic's binary carries an unfree license; allow exactly this package.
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

    # Enabling the module is all it takes: it comes with the package, built from
    # the pinned download above.
    nixosModules.default = {
      lib,
      pkgs,
      ...
    }: {
      imports = [./modules/easyanticheat-eos.nix];
      services.easyanticheat-eos.package = lib.mkDefault (mkPackage pkgs);
    };

    nixosModules.easyanticheat-eos = self.nixosModules.default;

    # The bare module, for hosts that supply their own package.
    nixosModules.without-package = ./modules/easyanticheat-eos.nix;

    formatter = nixpkgs.lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.alejandra);
  };
}
