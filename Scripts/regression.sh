#!/bin/bash
# Run the frozen suites in order. No unredacted fixtures are exported.
set -euo pipefail
if [[ $# != 3 ]]; then
    echo "Usage: bash Scripts/regression.sh MANIFEST_DIR BECH_DIR NEW_RESULTS_DIR" >&2
    exit 2
fi
suite=$1
external=$2
out=$3
mkdir "$out"
check() {
    swift run -c release --package-path Packages/RedactKit VeilCheck "$@"
}

# Do not open the holdout until development and historical gates have passed.
check --benchmark dev "$suite" "$out/dev-final.json"
check "$out/history"
check --bech "$external"
check --compact "$out/history-compact"
check --bech "$external" --compact
check --secure "$out/secure"
check --bech "$external" --secure
check --secure --compact "$out/secure-compact"
check --bech "$external" --secure --compact
for style in --rounded --marker; do
    check --bech "$external" --secure "$style"
    check --bech "$external" --secure --compact "$style"
done
check --benchmark blind "$suite" "$out/blind-final.json"
