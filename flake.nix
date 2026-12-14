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
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      mkHost =
        name:
        lib.nixosSystem {
          specialArgs = { inherit inputs vars; };
          modules = [ ./machines/${name} ];
        };
    in
    {
      nixosConfigurations = lib.genAttrs [
        "thinky"
        "sora"
      ] mkHost;

      formatter = lib.genAttrs systems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

      devShells = lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              docker-client
              docker-compose
              jq
              just
              opentofu
              rclone
              sops
            ];
          };
        }
      );
    };
}
