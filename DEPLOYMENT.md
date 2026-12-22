# CI and production deployment

The workflow in `.github/workflows/ci-cd.yml` runs CI for pull requests to
`main`, pushes to `main`, and manual runs. Only a successful `main` push or
manual run can deploy, through the protected GitHub `production` environment.
Use a branch and pull request for CI-only validation before merging.

## GitHub configuration

Create the `production` environment, restrict deployments to `main`, and
require reviewer approval. Configure these environment variables:

| Variable | Value or purpose |
| --- | --- |
| `PROD_SSH_HOST` | `62.72.29.98` |
| `PROD_SSH_USER` | `root` for the currently verified server configuration |
| `PROD_BACKEND_HEALTH_URL` | `https://rechelistpharma.com/admin/api/healthz` |
| `BACKEND_PHP84_COMPATIBILITY_CONFIRMED` | `true` only after reviewing the PHP 8.4 checks and accepting the remaining compatibility risk |

Configure these environment secrets:

| Secret | Purpose |
| --- | --- |
| `PROD_SSH_PASSWORD` | SSH password; passed to an `SSH_ASKPASS` helper through its environment, not on a command line |
| `PROD_SSH_KNOWN_HOSTS` | Out-of-band verified host-key entries for `62.72.29.98` |

The workflow uses password authentication, `SSH_ASKPASS_REQUIRE=force`, strict
host-key checking and a 30-second SSH keepalive. It does not use a private key,
`sshpass`, or `BatchMode`. Missing configuration fails before SSH. Access as
`root` is a known risk: a restricted deploy user and appropriate reload
permissions require a separately reviewed change to the server and scripts.

The frontend's GitHub `PROD_API_KEY` secret cannot be read back for comparison.
The deployment checks that the current frontend and backend runtime `API_KEY`
values match and that the public products endpoint accepts that key, without
printing either value. Ensure the frontend secret will continue to generate the
same runtime key.

## PHP and CI

The root Composer constraint `^8.1|^8.2|^8.3` already permits PHP 8.4 because
`^8.1` permits versions below 9.0. No platform requirements are ignored.
CI uses PHP 8.4, validates the manifests and lockfile, checks installed
platform requirements, and runs `php artisan test` with in-memory SQLite.
`composer validate --strict --no-check-all` retains strict validation while
excluding warnings about the project's existing wildcard version constraints.

On a fresh install, `wikimedia/composer-merge-plugin` can invoke an update and
change the lockfile. CI and production first install with
`--no-plugins --no-scripts`, then run the normal Composer install with plugins
and scripts enabled, and reject a changed lockfile. Path repositories are
mirrored (`COMPOSER_MIRROR_PATH_REPOS=1`) so Composer does not create relative
release symlinks. Production runs the normal install with `--no-dev
--prefer-dist --no-interaction --optimize-autoloader` on the server and checks
the production platform. Composer and transfer steps have timeouts.

The server was checked on PHP 8.4; Composer platform checks and the test suite
do not establish full application compatibility. Keep the explicit production
gate until the deployment owner accepts that risk. Composer reported security
advisories for existing locked dependencies during local installation; review
and remediate them separately.

**Production `APP_DEBUG` was found enabled.** This can expose sensitive error
details. Disable it through an approved production configuration change; this
workflow deliberately does not modify `.env`.

## Server layout and current preparation

The verified server uses Nginx and `php8.4-fpm` with the `www-data` pool.
CLI and FPM were upgraded to PHP 8.4.28, including the previously missing curl
and zip extensions, during the approved maintenance window. PHP-FPM's effective
OPcache configuration validates timestamps; the workflow nevertheless
reloads `php8.4-fpm` on both deployment and rollback.

The production layout is:

```text
/var/www/backend/rechelist -> /var/www/backend/rechelist-releases/current
/var/www/backend/rechelist-releases/current -> /var/www/backend/rechelist-releases/initial
/var/www/backend/rechelist-releases/<release-id>/
/var/www/backend/rechelist-shared/.env
/var/www/backend/rechelist-shared/storage/
```

Each release links `.env`, `storage`, and `public/storage` to absolute shared
paths. Nginx serves `/admin/storage/` from the last link. Before conversion,
`public/storage` and `storage/app/public` were separate directories. Their
contents were merged into shared `storage/app/public`, keeping the previously
public copy of three conflicting files; both originals are in the backup.
This matters because Botble writes uploads to `storage/app/public` when
`public/storage` is a symlink.

A full application archive and MySQL dump were created and checksum-verified at
`/var/backups/rechelist-20261222T091702Z` (root-only). A database restore was
not rehearsed. The original application directory is retained at
`/var/www/backend/.rechelist-layout-swap`; its large ZIP files moved with the
directory, but their contents were not modified. Other backups and tarballs
under `/var/www/backend` were not changed. The original directory is a
conversion fallback, **not** an ongoing backup of new shared uploads.

For a new server, perform the same preparation only in an approved maintenance
window: verify and restore-test full code, environment, both upload trees and
database backups outside the release directories; inspect Nginx, PHP-FPM,
permissions and upload conflicts; create the shared paths and an initial
release; then convert the fixed Nginx path and test both activation and
rollback. Never overwrite either upload tree blindly. Keep writes stopped while
copying and reconciling persistent data.

## Deployment and rollback

CI uploads source without `vendor`, `node_modules`, runtime storage, secrets or
backup archives. Hidden files are included so files such as `.htaccess` and the
deployment scripts survive artifact upload. The transfer uses compressed
`rsync` and checksummed server-side `--copy-dest` reuse of the previous release.
The observed test transfer sent about 0.5 MB instead of the roughly 50 MB source
tree. Composer dependencies are downloaded on the server, not uploaded.

After linking shared data, deployment installs locked dependencies, caches
configuration, and publishes admin/theme assets. It rejects missing previously
published asset files, switches `current` atomically and reloads PHP-FPM.
It does **not** run migrations, route caching, or view caching. A public
health check must return `{"status":"ok"}` and the new `X-Backend-Release`
header; further checks exercise the API key, admin, a public upload and a
published asset. Before the first new release, the initial release does not
have the health route and its public URL returns 404.

If switching or verification fails, the workflow attempts to restore the
previous `current` symlink, reload PHP-FPM, and verify the restored site.
An actual temporary release activation and rollback were tested during the
maintenance window. Cancellation, runner loss, or SSH loss can still interrupt
automatic recovery; monitor failed runs and check the server immediately.

For a manual rollback, identify a known-good release and, during an approved
maintenance window, run as root:

```bash
root=/var/www/backend/rechelist-releases
previous="$root/<known-good-release>"
test -d "$previous"
test ! -e "$root/.manual-rollback" && test ! -L "$root/.manual-rollback"
ln -s "$previous" "$root/.manual-rollback"
mv -Tf "$root/.manual-rollback" "$root/current"
systemctl reload php8.4-fpm
systemctl is-active php8.4-fpm
readlink -f "$root/current"
```

Verify the public API, admin and uploads afterward without printing secrets. The
health route returns 404 for `initial`; newer releases should return the
expected release header. Shared storage and the database are not rolled back
by switching code releases. Do not restore the pre-conversion directory without
first reconciling uploads and database changes. Release directories and
Composer caches are retained; inspect and prune old releases only with separate
approval. Deployment diagnostics are root-only under each release's
`.deployment/` directory and may contain sensitive details.
