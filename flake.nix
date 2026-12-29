{
  description = "shinsaber-nixos-modules";

  inputs = {
    nix-unstable.url = "nixpkgs/nixos-unstable";
    nixos.url = "nixpkgs/nixos-26.11";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    nixvim = {
      url = "github:nix-community/nixvim/nixos-26.11";
      inputs.nixpkgs.follows = "nixos";
    };
    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixos";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixos";
    };
  };

  outputs = { self, nixos, nix-unstable, home-manager, nixvim, disko, sops-nix, ... }:
    let
      systems       = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = nixos.lib.genAttrs systems;

      # Neovim (nixvim) et nixpkgs unstable pour une architecture donnée
      mkNixvim = module: system: nixvim.legacyPackages.${system}.makeNixvimWithModule {
        pkgs            = import nixos { inherit system; config.allowUnfree = true; };
        inherit module;
        extraSpecialArgs = self;
      };
      mkPackages = system: {
        nixvim       = mkNixvim ./packages/nvim system;
        nixvim-light = mkNixvim ./packages/nvim/light.nix system;
      };
      mkUnstable = system: import nix-unstable { inherit system; config.allowUnfree = true; };

      # Arguments de module calculés pour l'architecture du host, pas celle du poste
      moduleArgs = { pkgs, ... }:
        let system = pkgs.stdenv.hostPlatform.system;
        in {
          _module.args.packages = mkPackages system;
          _module.args.unstable = mkUnstable system;
        };
    in
    {
      nixos        = nixos;
      unstable     = nix-unstable;
      home-manager = home-manager;
      packages = forAllSystems mkPackages;
      checks   = forAllSystems (system: import ./tests { inherit self nixos system; });
      nixosModules = {
        general = {
          imports = [
            ./packages
            ./modules/general
            home-manager.nixosModules.home-manager
            disko.nixosModules.disko
            sops-nix.nixosModules.sops
            moduleArgs
          ];
        };
        server = {
          imports = [
            ./packages
            ./modules/server
          ];
        };
      };
      # Machine sans NixOS (Ubuntu…) : home-manager seul, voir docs/home-manager.md
      homeModules.general = {
        imports = [
          ./modules/home
          moduleArgs
        ];
      };
    };
}
