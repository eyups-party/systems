#!/usr/bin/env bash
set -euo pipefail
umask 077

: "${AWS_ACCESS_KEY_ID:?}" "${AWS_SECRET_ACCESS_KEY:?}" "${TF_VAR_state_endpoint:?}" "${TF_VAR_state_bucket:?}"

bucket=":s3:$TF_VAR_state_bucket"
state="$bucket/netbird/terraform.tfstate"
work=$(mktemp -d "${TMPDIR:-/tmp}/netbird-state.XXXXXXXX")
pending=
trap 'rm -rf -- "$work"; if [[ -n $pending ]]; then rm -f -- "$pending"; fi' EXIT

r2() {
    rclone --config /dev/null --s3-provider Cloudflare --s3-env-auth \
        --s3-endpoint "$TF_VAR_state_endpoint" --s3-no-check-bucket "$@"
}

snapshot() {
    local -a status
    if r2 cat --error-on-no-transfer "$state" 2>"$work/read-error" |
        jq -ces 'select(length == 1) | .[0] | select(.encryption_version == "v0" and (.encrypted_data | type == "string" and length > 0))' >"$1"; then
        return
    else
        status=("${PIPESTATUS[@]}")
    fi
    # rclone exits 9 when there is no state object to transfer yet.
    if [[ ${status[0]} == 9 && ! -s $1 ]]; then return 0; fi
    cat "$work/read-error" >&2
    echo 'Could not read an encrypted NetBird state snapshot.' >&2
    return 1
}

upload() {
    local key="backups/netbird/$name"
    if [[ ! -s $1 ]]; then
        echo 'The NetBird state object disappeared after apply.' >&2
        return 1
    fi
    # Single-part PutObject keeps the create-only precondition on the actual write.
    r2 copyto --no-check-dest --s3-use-multipart-uploads=false --header-upload 'If-None-Match: *' "$1" "$bucket/$key" || return
    printf 'R2 backup: %s\n' "$key"
}

name="netbird-$(date -u +%Y%m%dT%H%M%SZ)-${work##*.}.tfstate"
case "$1" in
    apply)
        if [[ $(tofu -chdir=tofu/netbird workspace show) != default ]] ||
            ! tofu -chdir=tofu/netbird show -json -plan=netbird.tfplan |
                jq -e '.variables.state_bucket.value == env.TF_VAR_state_bucket and .variables.state_endpoint.value == env.TF_VAR_state_endpoint' >/dev/null; then
            echo 'Use the default workspace and a saved plan for the current R2 backend.' >&2
            exit 1
        fi
        snapshot "$work/before"
        apply_status=0
        tofu -chdir=tofu/netbird apply -input=false -lock=true netbird.tfplan || apply_status=$?
        backup_failed=0
        if ! snapshot "$work/after"; then
            backup_failed=1
        elif ! cmp -s "$work/before" "$work/after"; then
            upload "$work/after" || backup_failed=1
        fi
        if ((backup_failed)); then
            echo 'State backup after apply failed. Check the state and retry with just tofu-backup; do not re-run apply just to back up.' >&2
            exit "$((apply_status == 0 ? 1 : apply_status))"
        fi
        exit "$apply_status"
        ;;
    backup)
        destination=${2:-}
        if [[ -n $destination ]]; then
            destination=$(cd -- "$destination" && pwd -P)
            case "$destination/" in
                "$(pwd -P)/"*) echo 'Choose a backup directory outside the repository.' >&2; exit 1 ;;
            esac
        fi
        snapshot "$work/state"
        if [[ ! -s $work/state ]]; then
            echo 'There is no NetBird state to back up.' >&2
            exit 1
        fi
        if [[ -z $destination ]]; then
            upload "$work/state"
        else
            pending=$(mktemp "$destination/.netbird-XXXXXXXX")
            cat "$work/state" >"$pending"
            mv -- "$pending" "$destination/$name"
            printf '%s\n' "$destination/$name"
        fi
        ;;
    *) echo 'Expected apply or backup.' >&2; exit 2 ;;
esac
