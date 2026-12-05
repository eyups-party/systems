{
  description = "Declarative infrastructure for servers, desktops, and macOS. Built with Nix.";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager-unstable = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    impermanence.url = "github:nix-community/impermanence";

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-unstable,
      nix-darwin,
      ...
    }@inputs:
    let
      vars = import ./vars.nix;
      specialArgs = { inherit inputs vars; };

      mkNixos =
        source: modules:
        source.lib.nixosSystem {
          inherit modules specialArgs;
        };
    in
    {
      nixosConfigurations = {
        thinky = mkNixos nixpkgs [ ./machines/thinky ];
        konata = mkNixos nixpkgs [ ./machines/konata ];
        chery = mkNixos nixpkgs-unstable [ ./machines/chery ];

        iso = mkNixos nixpkgs [
          (nixpkgs + "/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix")
          { nixpkgs.hostPlatform = "x86_64-linux"; }
          ./machines/iso
        ];
      };

      darwinConfigurations.misty = nix-darwin.lib.darwinSystem {
        inherit specialArgs;
        modules = [ ./machines/misty ];
      };

      formatter = {
        x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt-tree;
        aarch64-darwin = nixpkgs.legacyPackages.aarch64-darwin.nixfmt-tree;
      };
    };
}
