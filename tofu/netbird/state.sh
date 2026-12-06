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

apply_status=0
destination=
case "$1" in
    apply)
        if [[ $(tofu -chdir=tofu/netbird workspace show) != default ]] ||
            ! tofu -chdir=tofu/netbird show -json -plan=netbird.tfplan |
                jq -e '.variables.state_bucket.value == env.TF_VAR_state_bucket and .variables.state_endpoint.value == env.TF_VAR_state_endpoint' >/dev/null; then
            echo 'Use the default workspace and a saved plan for the current R2 backend.' >&2
            exit 1
        fi
        tofu -chdir=tofu/netbird apply -input=false -lock=true netbird.tfplan || apply_status=$?
        ;;
    backup)
        destination=${2:-}
        if [[ -n $destination ]]; then
            destination=$(cd -- "$destination" && pwd -P)
            case "$destination/" in
                "$(pwd -P)/"*) echo 'Choose a backup directory outside the repository.' >&2; exit 1 ;;
            esac
        fi
        ;;
    *) echo 'Expected apply or backup.' >&2; exit 2 ;;
esac

snapshot="$work/state.tfstate"
backup_status=0
# Validate the envelope without re-serializing it or staging unvalidated bytes.
if r2 cat --error-on-no-transfer "$state" |
    jq -Rjs 'select(length > 0) |
        if (fromjson | .encryption_version == "v0" and (.encrypted_data | type == "string" and length > 0))
        then . else error("Expected an encrypted OpenTofu state snapshot") end' >"$snapshot"; then
    if [[ ! -s $snapshot ]]; then
        echo 'The NetBird state object is empty.' >&2
        backup_status=1
    else
        name="netbird-$(date -u +%Y%m%dT%H%M%SZ)-${work##*.}.tfstate"
        if [[ -n $destination ]]; then
            pending=$(mktemp "$destination/.netbird-XXXXXXXX")
            cat "$snapshot" >"$pending"
            mv -- "$pending" "$destination/$name"
            printf '%s\n' "$destination/$name"
        else
            key="backups/netbird/$name"
            # Single-part PutObject applies the create-only precondition at R2.
            if r2 copyto --no-check-dest --s3-use-multipart-uploads=false \
                --header-upload 'If-None-Match: *' "$snapshot" "$bucket/$key"; then
                printf 'R2 backup: %s\n' "$key"
            else
                backup_status=1
            fi
        fi
    fi
elif [[ $? == 9 && ! -s $snapshot ]]; then
    # rclone reports no transfer when the state object does not exist yet.
    echo 'There is no NetBird state to back up.' >&2
    if [[ $1 == apply ]]; then exit "$apply_status"; fi
    exit 1
else
    backup_status=1
fi

if ((backup_status)) && [[ $1 == apply ]]; then
    echo 'State backup after apply failed. Check the state and retry with just tofu-backup; do not re-run apply just to back up.' >&2
fi
exit "$((apply_status == 0 ? backup_status : apply_status))"
