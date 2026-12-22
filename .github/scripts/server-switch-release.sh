#!/usr/bin/env bash
set -euo pipefail

action=${1:?Missing switch action}
release_id=${2:?Missing release ID}
previous=${3:?Missing previous release}
root=/var/www/backend/rechelist-releases
release="$root/$release_id"

[[ "$release_id" =~ ^[0-9a-f]{40}-[0-9]+-[0-9]+$ ]] || { echo 'Invalid release ID.' >&2; exit 1; }
[[ "$previous" =~ ^/var/www/backend/rechelist-releases/[a-zA-Z0-9._-]+$ && -d "$previous" ]] || { echo 'Invalid previous release.' >&2; exit 1; }
[[ -L "$root/current" ]] || { echo 'Current release symlink is missing.' >&2; exit 1; }
current=$(readlink -f "$root/current")
case "$action" in
  activate)
    [[ "$current" == "$previous" && -d "$release" ]] || { echo 'Current or target release changed unexpectedly.' >&2; exit 1; }
    target=$release
    ;;
  rollback)
    [[ "$current" == "$release" || "$current" == "$previous" ]] || { echo 'Refusing to overwrite an unrelated current release.' >&2; exit 1; }
    target=$previous
    ;;
  *)
    echo 'Invalid switch action.' >&2
    exit 1
    ;;
esac
temporary="$root/.$action-$release_id"
[[ ! -e "$temporary" && ! -L "$temporary" ]] || { echo 'Temporary switch link already exists.' >&2; exit 1; }
ln -s "$target" "$temporary"
mv -Tf "$temporary" "$root/current"
systemctl reload php8.4-fpm
systemctl is-active --quiet php8.4-fpm
[[ $(readlink -f "$root/current") == "$target" ]] || { echo 'Release switch verification failed.' >&2; exit 1; }
