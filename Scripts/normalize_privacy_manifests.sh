#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || ! -d "$1" ]]; then
  echo "Usage: $0 <privacy-manifest-root>" >&2
  exit 2
fi

python3 - "$1" <<'PY'
import plistlib
import sys
from pathlib import Path

root = Path(sys.argv[1])
manifests = list(root.rglob("PrivacyInfo.xcprivacy"))
for candidate in manifests:
    with candidate.open("rb") as manifest_file:
        data = plistlib.load(manifest_file)
    domains = data.get("NSPrivacyTrackingDomains", [])
    if not domains:
        continue
    data["NSPrivacyTrackingDomains"] = [
        domain.removeprefix("https://") if isinstance(domain, str) else domain
        for domain in domains
    ]
    if data.get("NSPrivacyTracking") is not True:
        raise SystemExit(f"Adjust privacy tracking domains require NSPrivacyTracking=true: {candidate}")
    candidate.chmod(candidate.stat().st_mode | 0o200)
    with candidate.open("wb") as manifest_file:
        plistlib.dump(data, manifest_file, fmt=plistlib.FMT_XML, sort_keys=False)
    print(f"Normalized privacy manifest: {candidate}")

PY
