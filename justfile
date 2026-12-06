fmt:
    nix fmt

lint:
    nix run --inputs-from . nixpkgs#statix -- check .
    nix run --inputs-from . nixpkgs#deadnix -- --fail .

check: lint
    nix flake check --no-build

build host:
    nix build .#nixosConfigurations.{{host}}.config.system.build.toplevel
