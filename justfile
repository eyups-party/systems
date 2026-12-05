fmt:
    nix fmt

lint:
    nix run nixpkgs#statix -- check .
    nix run nixpkgs#deadnix -- .

check: lint
    nix flake check --no-build

build host:
    nix build .#nixosConfigurations.{{host}}.config.system.build.toplevel
