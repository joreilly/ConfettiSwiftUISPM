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
import json, os, sys, urllib.request

manifest_path, base_url, out_dir = sys.argv[1], sys.argv[2].rstrip("/"), sys.argv[3]
with open(manifest_path, "r", encoding="utf-8") as f:
    manifest = json.load(f)

blob_base = (manifest.get("blobBase") or "blobs/").lstrip("/")
asset_base = (manifest.get("assetBase") or "assets/").lstrip("/")

def fetch(rel_path: str, dest: str) -> None:
    if os.path.isfile(dest) and os.path.getsize(dest) > 0:
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    url = f"{base_url}/{rel_path}"
    urllib.request.urlretrieve(url, dest)

seen_blobs = set()
for tpl in manifest.get("templates", []):
    sha = tpl["sha256"]
    if sha in seen_blobs:
        continue
    seen_blobs.add(sha)
    fetch(f"{blob_base}{sha}.rc", os.path.join(out_dir, "blobs", f"{sha}.rc"))

for asset in manifest.get("assets", []):
    sha = asset["sha256"]
    mime = asset.get("mime", "")
    ext = mime.split("/")[-1].split("+")[0] if "/" in mime else "bin"
    name = f"{sha}.{ext}"
    fetch(f"{asset_base}{name}", os.path.join(out_dir, "assets", name))

print(f"Bundled {len(seen_blobs)} template blobs and {len(manifest.get('assets', []))} assets into {out_dir}")
PY
