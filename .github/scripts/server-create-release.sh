#!/usr/bin/env bash
set -euo pipefail

release_id=${1:?Missing release ID}
[[ "$release_id" =~ ^[0-9a-f]{40}-[0-9]+-[0-9]+$ ]] || { echo 'Invalid release ID.' >&2; exit 1; }
mkdir -m 0755 "/var/www/backend/rechelist-releases/$release_id"
