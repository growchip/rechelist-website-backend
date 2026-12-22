#!/usr/bin/env bash
set -euo pipefail
umask 077

release_id=${1:?Missing release ID}
previous=${2:?Missing previous release}
root=/var/www/backend/rechelist-releases
shared=/var/www/backend/rechelist-shared
release="$root/$release_id"

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ "$release_id" =~ ^[0-9a-f]{40}-[0-9]+-[0-9]+$ ]] || fail 'Invalid release ID.'
[[ "$previous" =~ ^/var/www/backend/rechelist-releases/[a-zA-Z0-9._-]+$ ]] || fail 'Invalid previous release.'
[[ $(readlink -f "$root/current") == "$previous" ]] || fail 'The current release changed during staging.'
[[ -d "$release" && ! -L "$release" ]] || fail 'The staged release is missing.'
[[ ! -e "$release/.env" && ! -L "$release/.env" ]] || fail 'Unexpected release environment file.'
[[ ! -e "$release/storage" && ! -L "$release/storage" ]] || fail 'Unexpected release storage.'
[[ ! -e "$release/public/storage" && ! -L "$release/public/storage" ]] || fail 'Unexpected public storage.'
[[ ! -e "$release/.composer" && ! -e "$release/.deployment" ]] || fail 'Unexpected release metadata.'
[[ -f "$shared/.env" && -d "$shared/storage/app/public" ]] || fail 'Shared environment or storage is missing.'

ln -s "$shared/.env" "$release/.env"
ln -s "$shared/storage" "$release/storage"
ln -s "$shared/storage/app/public" "$release/public/storage"
mkdir -p "$release/bootstrap/cache" "$release/.composer"
chown -R www-data:www-data "$release"
chmod -R u+rwX "$release/bootstrap/cache"
install -d -m 0700 "$release/.deployment"
runuser -u www-data -- test -r "$release/.env" || fail 'PHP-FPM cannot read the environment.'
runuser -u www-data -- test -w "$release/storage" || fail 'PHP-FPM cannot write storage.'
runuser -u www-data -- test -w "$release/bootstrap/cache" || fail 'PHP-FPM cannot write bootstrap/cache.'

cd "$release"
before=$(sha256sum composer.lock | cut -d ' ' -f 1)
if ! timeout 20m runuser -u www-data -- env COMPOSER_HOME="$release/.composer" COMPOSER_MIRROR_PATH_REPOS=1 composer install --no-dev --no-plugins --no-scripts --prefer-dist --no-interaction --no-progress --optimize-autoloader > "$release/.deployment/composer-stage-one.log" 2>&1; then
  fail "Composer initial install failed; inspect $release/.deployment/composer-stage-one.log on the server."
fi
if ! timeout 20m runuser -u www-data -- env COMPOSER_HOME="$release/.composer" COMPOSER_MIRROR_PATH_REPOS=1 composer install --no-dev --prefer-dist --no-interaction --no-progress --optimize-autoloader > "$release/.deployment/composer-stage-two.log" 2>&1; then
  fail "Composer install failed; inspect $release/.deployment/composer-stage-two.log on the server."
fi
[[ "$before" == "$(sha256sum composer.lock | cut -d ' ' -f 1)" ]] || fail 'Composer modified the lock file.'
if ! timeout 3m runuser -u www-data -- env COMPOSER_HOME="$release/.composer" COMPOSER_MIRROR_PATH_REPOS=1 composer validate --strict --no-check-all --no-interaction > "$release/.deployment/composer-validate.log" 2>&1; then
  fail "Composer validation failed; inspect $release/.deployment/composer-validate.log on the server."
fi
if ! timeout 3m runuser -u www-data -- env COMPOSER_HOME="$release/.composer" COMPOSER_MIRROR_PATH_REPOS=1 composer check-platform-reqs --no-dev > "$release/.deployment/composer-platform.log" 2>&1; then
  fail "Composer platform check failed; inspect $release/.deployment/composer-platform.log on the server."
fi
[[ -z $(find "$release" -type l ! -lname '/*' -print -quit) ]] || fail 'The release contains a relative symlink.'

if ! timeout 3m runuser -u www-data -- env BACKEND_RELEASE_ID="$release_id" php artisan config:cache --no-ansi > "$release/.deployment/artisan-config.log" 2>&1; then
  fail "Config caching failed; inspect $release/.deployment/artisan-config.log on the server."
fi
chmod 0640 "$release/bootstrap/cache/config.php"
if ! timeout 5m runuser -u www-data -- php artisan cms:publish:assets --no-ansi > "$release/.deployment/artisan-assets.log" 2>&1; then
  fail "Asset publication failed; inspect $release/.deployment/artisan-assets.log on the server."
fi
for sub in vendor/core themes; do
  [[ -d "$previous/public/$sub" && -d "$release/public/$sub" ]] || fail "Missing published $sub assets."
  if ! rsync -rnic --out-format='%i' "$previous/public/$sub/" "$release/public/$sub/" | awk '/^>f/ && substr($0,3,9) == "+++++++++" {missing++} END {if (missing) exit 1}'; then
    fail "Published $sub assets are missing files present in the previous release."
  fi
done
if ! timeout 3m runuser -u www-data -- php artisan route:list --path=api/healthz --json > "$release/.deployment/health-route.json" 2> "$release/.deployment/health-route.log"; then
  fail "Health route inspection failed; inspect $release/.deployment/health-route.log on the server."
fi
php -r '$routes=json_decode(file_get_contents($argv[1]), true, 512, JSON_THROW_ON_ERROR); foreach ($routes as $route) if (($route["uri"] ?? "") === "api/healthz") exit(0); exit(1);' "$release/.deployment/health-route.json" || fail 'Health route is missing.'
echo 'Release prepared successfully.'
