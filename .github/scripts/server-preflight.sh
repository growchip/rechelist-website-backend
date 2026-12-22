#!/usr/bin/env bash
set -euo pipefail

release_id=${1:?Missing release ID}
root=/var/www/backend/rechelist-releases
shared=/var/www/backend/rechelist-shared

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ "$release_id" =~ ^[0-9a-f]{40}-[0-9]+-[0-9]+$ ]] || fail 'Invalid release ID.'
[[ $(id -u) -eq 0 ]] || fail 'The current server setup requires the root deploy user.'
[[ -L /var/www/backend/rechelist ]] || fail 'The backend release layout has not been configured.'
[[ $(readlink /var/www/backend/rechelist) == "$root/current" ]] || fail 'Unexpected backend symlink.'
[[ -L "$root/current" ]] || fail 'The current release symlink is missing.'
previous=$(readlink -f "$root/current")
[[ "$previous" =~ ^/var/www/backend/rechelist-releases/[a-zA-Z0-9._-]+$ ]] || fail 'Invalid previous release.'
[[ -f "$previous/artisan" && -d "$previous/public/vendor/core" && -d "$previous/public/themes" ]] || fail 'Previous release is incomplete.'
[[ ! -e "$root/$release_id" && ! -L "$root/$release_id" ]] || fail 'Release ID already exists.'
[[ -f "$shared/.env" && -d "$shared/storage/app/public" ]] || fail 'Shared environment or storage is missing.'
runuser -u www-data -- test -r "$shared/.env" || fail 'PHP-FPM cannot read the shared environment.'
runuser -u www-data -- test -w "$shared/storage" || fail 'PHP-FPM cannot write shared storage.'
runuser -u www-data -- test -w "$shared/storage/app/public" || fail 'PHP-FPM cannot write shared uploads.'
runuser -u www-data -- php -r 'exit(PHP_VERSION_ID >= 80400 && PHP_VERSION_ID < 80500 && extension_loaded("curl") && extension_loaded("zip") ? 0 : 1);' || fail 'PHP 8.4 CLI with curl and zip is required.'
php-fpm8.4 -v >/dev/null || fail 'PHP 8.4 FPM is unavailable.'
systemctl is-active --quiet php8.4-fpm || fail 'PHP 8.4 FPM is not running.'
[[ $(systemctl show php8.4-fpm -p CanReload --value) == yes ]] || fail 'PHP 8.4 FPM cannot be reloaded.'
command -v composer >/dev/null || fail 'Composer is unavailable.'
command -v rsync >/dev/null || fail 'rsync is unavailable.'
printf '%s\n' "$previous"
