#!/usr/bin/env bash
# Fetch the published Confetti Livery catalog from joreilly/Confetti (`livery-templates` branch)
# into ConfettiSwiftUI/livery/<series>/ so it is bundled into the app for offline first-frame rendering.
set -euo pipefail

series="${1:-confetti}"
base_url="${2:-https://raw.githubusercontent.com/joreilly/Confetti/livery-templates/catalogs/${series}}"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out_dir="${3:-$repo_root/ConfettiSwiftUI/livery/${series}}"

mkdir -p "$out_dir/blobs" "$out_dir/assets"

manifest_tmp="$(mktemp)"
trap 'rm -f "$manifest_tmp"' EXIT

echo "Fetching Livery catalog manifest: ${base_url}/manifest.json"
curl -fsSL "${base_url}/manifest.json" -o "$manifest_tmp"
mv "$manifest_tmp" "$out_dir/manifest.json"

python3 - "$out_dir/manifest.json" "$base_url" "$out_dir" <<'PY'
import hashlib, json, os, sys, tempfile, urllib.request

manifest_path, base_url, out_dir = sys.argv[1], sys.argv[2].rstrip("/"), sys.argv[3]
with open(manifest_path, "r", encoding="utf-8") as f:
    manifest = json.load(f)

blob_base = (manifest.get("blobBase") or "blobs/").lstrip("/")
asset_base = (manifest.get("assetBase") or "assets/").lstrip("/")

def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def fetch(rel_path: str, dest: str, expected_sha: str) -> None:
    if os.path.isfile(dest) and sha256_file(dest) == expected_sha:
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    url = f"{base_url}/{rel_path}"
    fd, tmp_path = tempfile.mkstemp(dir=os.path.dirname(dest), prefix=".tmp-")
    os.close(fd)
    try:
        urllib.request.urlretrieve(url, tmp_path)
        actual = sha256_file(tmp_path)
        if actual != expected_sha:
            raise RuntimeError(f"SHA-256 mismatch for {url}: expected {expected_sha}, got {actual}")
        os.replace(tmp_path, dest)
    except Exception:
        if os.path.exists(tmp_path):
            os.remove(tmp_path)
        raise

seen_blobs = set()
for tpl in manifest.get("templates", []):
    sha = tpl["sha256"]
    if sha in seen_blobs:
        continue
    seen_blobs.add(sha)
    fetch(f"{blob_base}{sha}.rc", os.path.join(out_dir, "blobs", f"{sha}.rc"), sha)

seen_assets = set()
for asset in manifest.get("assets", []):
    sha = asset["sha256"]
    mime = asset.get("mime", "")
    ext = mime.split("/")[-1].split("+")[0] if "/" in mime else "bin"
    name = f"{sha}.{ext}"
    seen_assets.add(name)
    fetch(f"{asset_base}{name}", os.path.join(out_dir, "assets", name), sha)

# Prune stale blobs and assets no longer referenced by the current manifest.
blobs_dir = os.path.join(out_dir, "blobs")
for fname in os.listdir(blobs_dir):
    if fname.endswith(".rc") and fname[:-3] not in seen_blobs:
        os.remove(os.path.join(blobs_dir, fname))

assets_dir = os.path.join(out_dir, "assets")
for fname in os.listdir(assets_dir):
    if fname not in seen_assets:
        os.remove(os.path.join(assets_dir, fname))

print(f"Bundled {len(seen_blobs)} template blobs and {len(seen_assets)} assets into {out_dir}")
PY
