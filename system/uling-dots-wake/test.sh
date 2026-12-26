#!/usr/bin/env bash
set -euo pipefail

script="$(dirname "${BASH_SOURCE[0]}")/uling-dots-wake"
fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

run_dry() {
    ULING_DOTS_WAKE_TEST_LOCAL_RTC=no "$script" --dry-run "$@"
}

assert_output() {
    local expected=$1
    shift
    local output
    output=$(run_dry "$@") || fail "dry-run $* returned failure"
    [[ $output == *"$expected"* ]] || fail "dry-run $* did not report '$expected': $output"
}

assert_rejected() {
    if run_dry "$@" >/dev/null 2>&1; then
        fail "accepted invalid arguments: $*"
    fi
}


now=$(date +%s)
soon=$((now + 120))
assert_output "would set RTC wakealarm to $soon" set "$soon"
assert_output "would set RTC wakealarm to $soon" set "000$soon"
assert_output "would set RTC wakealarm to $((now + 691000))" set "$((now + 691000))"
assert_output "would clear RTC wakealarm" clear
assert_rejected set 12x
assert_rejected set "+$soon"
assert_rejected set "$now"
assert_rejected set "$((now + 691500))"
assert_rejected set 999999999999999999999999999
assert_rejected set "$soon" extra
assert_rejected set
assert_rejected clear extra

fixture_dir=$(mktemp -d)
trap 'rm -rf -- "$fixture_dir"' EXIT

# RTC-local mode must be rejected both by timedatectl and the adjtime fallback.
if ULING_DOTS_WAKE_TEST_LOCAL_RTC=yes "$script" --dry-run clear >/dev/null 2>&1; then
    fail "accepted a local-time RTC"
fi
mkdir -p -- "$fixture_dir/bin"
cat >"$fixture_dir/bin/timedatectl" <<'EOF'
#!/bin/sh
printf 'no\n'
EOF
chmod +x "$fixture_dir/bin/timedatectl"
printf '0.0 0 0\n0\nLOCAL\n' >"$fixture_dir/adjtime"
if PATH="$fixture_dir/bin:$PATH" ULING_DOTS_WAKE_TEST_ADJTIME_FILE="$fixture_dir/adjtime" \
    "$script" --dry-run clear >/dev/null 2>&1; then
    fail "accepted an RTC marked LOCAL in /etc/adjtime"
fi

# Simulate sysfs and the root-owned ownership record without touching the host.
fake_wakealarm=$fixture_dir/wakealarm
fake_owned=$fixture_dir/owned
printf '0\n' >"$fake_wakealarm"
fake_call() {
    ULING_DOTS_WAKE_TEST_LOCAL_RTC=no \
    ULING_DOTS_WAKE_TEST_WAKEALARM="$fake_wakealarm" \
    ULING_DOTS_WAKE_TEST_OWNED="$fake_owned" \
        "$script" --dry-run "$@"
}
fake_value() {
    local value
    value=$(<"$1")
    printf '%s' "$value"
}

output=$(fake_call set "$soon") || fail "fake set returned failure"
[[ $output == *"would set RTC wakealarm to $soon"* ]] || fail "fake set did not report the programmed epoch: $output"
[[ $(fake_value "$fake_wakealarm") == "$soon" ]] || fail "fake sysfs wakealarm was not set"
[[ $(fake_value "$fake_owned") == "$soon" ]] || fail "fake ownership record was not saved"

replacement=$((soon + 60))
output=$(fake_call set "$replacement") || fail "owned alarm could not be replaced"
[[ $output == *"would set RTC wakealarm to $replacement"* ]] || fail "owned alarm replacement was not reported: $output"
[[ $(fake_value "$fake_wakealarm") == "$replacement" ]] || fail "owned alarm was not replaced"
[[ $(fake_value "$fake_owned") == "$replacement" ]] || fail "replacement ownership record was not saved"
output=$(fake_call set "$replacement") || fail "setting an already-owned alarm returned failure"
[[ $output == *"already owned"* ]] || fail "idempotent set was not reported: $output"

# A future alarm without a matching ownership record belongs to another caller.
rm -f -- "$fake_owned"
foreign=$((replacement + 60))
printf '%s\n' "$foreign" >"$fake_wakealarm"
if output=$(fake_call set "$soon" 2>&1); then
    fail "set replaced a foreign future RTC alarm"
fi
[[ $output == *"foreign RTC wakealarm"* ]] || fail "foreign alarm refusal was unclear: $output"
[[ $(fake_value "$fake_wakealarm") == "$foreign" ]] || fail "foreign future alarm was modified"
[[ ! -e $fake_owned ]] || fail "foreign alarm refusal created an ownership record"

# clear is a no-op without ownership, even when another caller has a future alarm.
output=$(fake_call clear) || fail "clear without ownership returned failure"
[[ $output == *"not owned"* ]] || fail "clear without ownership was not reported: $output"
[[ $(fake_value "$fake_wakealarm") == "$foreign" ]] || fail "clear without ownership changed the foreign alarm"

# Stale ownership cannot clear a different alarm and is discarded.
printf '%s\n' "$soon" >"$fake_owned"
output=$(fake_call clear) || fail "clear with stale ownership returned failure"
[[ $output == *"not owned"* ]] || fail "stale ownership was not reported: $output"
[[ $(fake_value "$fake_wakealarm") == "$foreign" ]] || fail "clear with stale ownership changed the foreign alarm"
[[ ! -e $fake_owned ]] || fail "stale ownership record was not discarded"

# Only a matching owned alarm may be cleared.
printf '%s\n' "$replacement" >"$fake_wakealarm"
printf '%s\n' "$replacement" >"$fake_owned"
output=$(fake_call clear) || fail "clear of owned alarm returned failure"
[[ $output == *"would clear RTC wakealarm"* ]] || fail "owned alarm clear was not reported: $output"
[[ $(fake_value "$fake_wakealarm") == 0 ]] || fail "owned alarm was not cleared"
[[ ! -e $fake_owned ]] || fail "ownership record remained after clear"

printf 'Wake helper tests passed.\n'
