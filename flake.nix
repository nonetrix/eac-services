{
  description = "Easy Anti-Cheat (Epic Online Services) systemd service for NixOS";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {
    self,
    nixpkgs,
  }: let
    meta = builtins.fromJSON (builtins.readFile ./version.json);

    # The endpoint serves Epic's setup program, which is also the service. The
    # URL is a rolling "latest", so the hash is the actual pin.
    mkPackage = pkgs:
      pkgs.callPackage ./pkgs/easyanticheat-eos.nix {
        inherit (meta) version;
        src = pkgs.fetchurl {
          inherit (meta) url;
          hash = meta.sha256;
        };
      };

    systems = ["x86_64-linux"];

    # Epic's binary is unfree; allow exactly this package.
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

    # So that `nix flake check` actually builds the pinned download instead of
    # only evaluating it.
    checks = nixpkgs.lib.genAttrs systems (system: {
      default = self.packages.${system}.default;
    });

    formatter = nixpkgs.lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.alejandra);
  };
}
