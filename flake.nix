{
  description = "Declarative infrastructure for servers, desktops, and macOS. Built with Nix.";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, ... }@inputs:
    let
      inherit (nixpkgs) lib;
      vars = import ./vars.nix;

      mkHost =
        name:
        lib.nixosSystem {
          specialArgs = { inherit inputs vars; };
          modules = [ ./machines/${name} ];
        };
    in
    {
      nixosConfigurations = lib.genAttrs [ "thinky" ] mkHost;

      formatter = lib.genAttrs [ "x86_64-linux" "aarch64-darwin" ] (
        system: nixpkgs.legacyPackages.${system}.nixfmt-tree
      );
    };
}
