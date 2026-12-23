#!/usr/bin/env bash
# Prints the version of catobyte_dwh, read from dwh_meta.c_version.
set -euo pipefail
cd "$(dirname "$0")/.."
grep -oE "c_version CONSTANT VARCHAR2\([0-9]+\) := '[^']+'" src/packages/dwh_meta.pks | grep -oE "'[^']+'" | tr -d "'"
