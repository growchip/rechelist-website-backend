import hashlib
import json
import pathlib
import shlex
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

expected = sys.argv[1]


def env_key(path):
    for line in pathlib.Path(path).read_text().splitlines():
        if line.startswith("API_KEY="):
            parts = shlex.split(line.split("=", 1)[1], comments=True)
            return parts[0] if parts else ""
    return ""


def main():
    front = env_key("/var/www/frontend/rechelist-shared/.env")
    back = env_key("/var/www/backend/rechelist/.env")
    if not front or front != back:
        raise SystemExit("Frontend and backend runtime API keys do not match.")

    url = "https://rechelistpharma.com/admin/api/healthz"
    for _ in range(12):
        try:
            with urllib.request.urlopen(url, timeout=15) as response:
                ok = (
                    expected != "initial"
                    and response.status == 200
                    and response.headers.get("X-Backend-Release") == expected
                    and json.load(response).get("status") == "ok"
                )
        except urllib.error.HTTPError as error:
            ok = expected == "initial" and error.code == 404
        except (urllib.error.URLError, TimeoutError, ValueError):
            ok = False
        if ok:
            break
        time.sleep(3)
    else:
        raise SystemExit("Public health route did not reflect the expected release.")

    request = urllib.request.Request(
        "https://rechelistpharma.com/admin/api/v1/products",
        headers={"X-API-KEY": front},
    )
    with urllib.request.urlopen(request, timeout=30) as response:
        if response.status != 200:
            raise SystemExit("Public API check failed.")
    with urllib.request.urlopen("https://rechelistpharma.com/admin", timeout=30) as response:
        if response.status != 200:
            raise SystemExit("Public admin check failed.")

    public = pathlib.Path("/var/www/backend/rechelist/public")
    for folder, prefix, extensions in (
        ("storage", "storage", {".jpg", ".jpeg", ".png", ".webp", ".svg"}),
        ("vendor/core", "vendor/core", {".css", ".js"}),
    ):
        base = public / folder
        sample = next(
            (p for p in base.rglob("*") if p.is_file() and p.suffix.lower() in extensions),
            None,
        )
        if sample is None:
            raise SystemExit("Required public asset sample is missing.")
        target = (
            "https://rechelistpharma.com/admin/"
            + prefix
            + "/"
            + urllib.parse.quote(sample.relative_to(base).as_posix())
        )
        with urllib.request.urlopen(target, timeout=30) as response:
            if response.status != 200 or hashlib.sha256(response.read()).digest() != hashlib.sha256(sample.read_bytes()).digest():
                raise SystemExit("Public asset check failed.")
    print("Public release, API, admin, upload and published asset checks passed.")


try:
    main()
except (OSError, ValueError) as error:
    raise SystemExit(f"Public verification failed: {type(error).__name__}.") from None
