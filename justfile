fmt:
    nix fmt

lint:
    nix run --inputs-from . nixpkgs#statix -- check .
    nix run --inputs-from . nixpkgs#deadnix -- --fail .

check: lint
    nix flake check --no-build

build host:
    nix build .#nixosConfigurations.{{host}}.config.system.build.toplevel

tofu-check:
    tofu fmt -check -diff -recursive tofu
    tofu -chdir=tofu/netbird init -backend=false -input=false -lockfile=readonly
    tofu -chdir=tofu/netbird validate

tofu-init:
    sops exec-env secrets/tofu.yaml 'tofu -chdir=tofu/netbird init -input=false -lockfile=readonly'

tofu-plan:
    sops exec-env secrets/tofu.yaml 'tofu -chdir=tofu/netbird plan -input=false -lock=true -out=netbird.tfplan'

tofu-show:
    sops exec-env secrets/tofu.yaml 'tofu -chdir=tofu/netbird show -plan=netbird.tfplan'

[confirm("Apply the reviewed NetBird plan?")]
tofu-apply:
    sops exec-env secrets/tofu.yaml 'exec bash tofu/netbird/state.sh apply'

[positional-arguments]
tofu-backup directory="":
    TOFU_BACKUP_DIR="$1" sops exec-env secrets/tofu.yaml 'exec bash tofu/netbird/state.sh backup "$TOFU_BACKUP_DIR"'
