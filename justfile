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
    sops exec-env secrets/tofu.yaml 'tofu -chdir=tofu/netbird apply -input=false -lock=true netbird.tfplan'

[positional-arguments]
tofu-backup directory:
    #!/usr/bin/env bash
    set -euo pipefail
    umask 077
    destination=$(cd -- "$1" && pwd -P)
    case "$destination/" in
        "$(pwd -P)/"*) echo "Choose a backup directory outside the repository." >&2; exit 1 ;;
    esac
    pending=$(mktemp "$destination/.netbird-XXXXXXXX")
    trap 'rm -f -- "$pending"' EXIT
    sops exec-env secrets/tofu.yaml '
        : "${AWS_ACCESS_KEY_ID:?}" "${AWS_SECRET_ACCESS_KEY:?}" "${TF_VAR_state_endpoint:?}" "${TF_VAR_state_bucket:?}"
        exec rclone cat --config /dev/null --s3-provider Cloudflare --s3-env-auth --s3-endpoint "$TF_VAR_state_endpoint" \
            ":s3:$TF_VAR_state_bucket/netbird/terraform.tfstate"
    ' | jq -ces 'select(length == 1) | .[0] | select(.encryption_version == "v0" and (.encrypted_data | type == "string" and length > 0))' > "$pending"
    backup="$destination/netbird-$(date -u +%Y%m%dT%H%M%SZ)-${pending##*-}.tfstate"
    mv -- "$pending" "$backup"
    printf '%s\n' "$backup"
