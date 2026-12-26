#!/usr/bin/env bash
set -euo pipefail

if (( EUID != 0 )); then
    printf 'Run this installer as root (for example: sudo bash %s).\n' "$0" >&2
    exit 1
fi

if ! command -v visudo >/dev/null 2>&1; then
    printf 'visudo is required to validate the sudoers rule.\n' >&2
    exit 1
fi

user=${SUDO_USER:-}
if [[ -z $user ]]; then
    printf 'Run this installer with sudo from the user account that uses UlingDots.\n' >&2
    exit 1
fi
if [[ ! $user =~ ^[A-Za-z_][A-Za-z0-9_.-]*$ ]] \
    || ! id -u "$user" >/dev/null 2>&1 \
    || [[ $(id -u "$user") == 0 ]]; then
    printf 'Not an existing non-root user: %s\n' "$user" >&2
    exit 1
fi

source_dir=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
readonly helper_source="$source_dir/uling-dots-wake"
readonly helper_target=/usr/local/bin/uling-dots-wake
readonly sudoers_dir=/etc/sudoers.d
readonly sudoers_target=$sudoers_dir/uling-dots-wake

test -f "$helper_source"
install -o root -g root -m 0755 "$helper_source" "$helper_target"

if [[ ! -d $sudoers_dir ]]; then
    install -d -o root -g root -m 0750 "$sudoers_dir"
fi
temp_sudoers=$(mktemp "$sudoers_dir/.uling-dots-wake.XXXXXX")
sudoers_backup=
cleanup() {
    if [[ -n ${temp_sudoers:-} && -e $temp_sudoers ]]; then
        rm -f -- "$temp_sudoers"
    fi
    if [[ -n ${sudoers_backup:-} && -e $sudoers_backup ]]; then
        rm -f -- "$sudoers_backup"
    fi
}
trap cleanup EXIT
printf '%s ALL=(root) NOPASSWD: %s clear, %s set *\n' \
    "$user" "$helper_target" "$helper_target" >"$temp_sudoers"
chown root:root -- "$temp_sudoers"
chmod 0440 -- "$temp_sudoers"
visudo -c -f "$temp_sudoers"

if [[ -e $sudoers_target || -L $sudoers_target ]]; then
    sudoers_backup=$(mktemp "$sudoers_dir/.uling-dots-wake.backup.XXXXXX")
    cp -a -- "$sudoers_target" "$sudoers_backup"
fi

mv -f -- "$temp_sudoers" "$sudoers_target"
temp_sudoers=
if ! visudo -c; then
    printf 'The full sudoers validation failed; restoring the previous drop-in.\n' >&2
    if [[ -n $sudoers_backup ]]; then
        if mv -f -- "$sudoers_backup" "$sudoers_target"; then
            sudoers_backup=
        else
            printf 'Could not restore the previous drop-in; backup retained at %s.\n' "$sudoers_backup" >&2
            sudoers_backup=
            exit 1
        fi
    else
        rm -f -- "$sudoers_target"
    fi
    exit 1
fi
if [[ -n $sudoers_backup ]]; then
    rm -f -- "$sudoers_backup"
    sudoers_backup=
fi

printf 'Installed %s and %s.\n' "$helper_target" "$sudoers_target"
