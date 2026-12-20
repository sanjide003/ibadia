#!/usr/bin/env bash
set -euo pipefail

if ! command -v flutter >/dev/null 2>&1; then
  echo "Installing Flutter SDK for Vercel..."
  FLUTTER_DIR="/tmp/flutter"
  if [ ! -d "$FLUTTER_DIR" ]; then
    git clone https://github.com/flutter/flutter.git -b stable --depth 1 "$FLUTTER_DIR"
  fi
  export PATH="$FLUTTER_DIR/bin:$PATH"
fi

REPO_SLUG="${GITHUB_REPOSITORY:-sanjide003/ibadia}"
WEB_URL="${WEB_APP_URL:-https://ibadia.vercel.app}"
APK_URL="${ANDROID_APK_URL:-https://github.com/${REPO_SLUG}/releases/download/latest/Ibadia.apk}"
MANIFEST_URL="${UPDATE_MANIFEST_URL:-https://github.com/${REPO_SLUG}/releases/download/latest/version.json}"
RAW_VER=$(grep -E '^version:' pubspec.yaml | awk '{print $2}')
APP_VER="${RAW_VER%%+*}"
BUILD_NUM="${APP_BUILD_NUMBER:-${RAW_VER#*+}}"
COMMIT_SHA="${VERCEL_GIT_COMMIT_SHA:-}"

flutter --version
flutter pub get
flutter build web --release \
  --dart-define=QURAN_API_KEY="${QURAN_API_KEY:-}" \
  --dart-define=WEB_APP_URL="${WEB_URL}" \
  --dart-define=ANDROID_APK_URL="${APK_URL}" \
  --dart-define=UPDATE_MANIFEST_URL="${MANIFEST_URL}" \
  --dart-define=APP_BUILD_NUMBER="${BUILD_NUM}" \
  --dart-define=APP_COMMIT="${COMMIT_SHA}"

cat > build/web/app_version.json <<EOF
{
  "version": "${APP_VER}",
  "buildNumber": ${BUILD_NUM},
  "commit": "${COMMIT_SHA}",
  "apkUrl": "${APK_URL}",
  "updatedAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF

# Mirror Android release version.json publicly under /downloads/ (works for public repos without GITHUB_TOKEN).
# Large Ibadia.apk is mirrored only when GITHUB_TOKEN or MIRROR_APK_ON_VERCEL=true is set so Vercel file-size limits are respected.
GH_AUTH="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
MIRROR_APK="${MIRROR_APK_ON_VERCEL:-false}"
mkdir -p build/web/downloads
if [ -n "${GH_AUTH}" ]; then
  echo "Mirroring latest Android release assets (with auth) into build/web/downloads/..."
  RELEASE_JSON=$(curl -fsSL -H "Authorization: Bearer ${GH_AUTH}" -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/${REPO_SLUG}/releases/tags/latest" || true)
  if [ -n "${RELEASE_JSON}" ]; then
    python3 - <<'PY' "${RELEASE_JSON}" "${GH_AUTH}" "${WEB_URL}"
import json, sys, urllib.request

release = json.loads(sys.argv[1])
token = sys.argv[2]
web_url = sys.argv[3].rstrip("/")
assets = {a["name"]: a["url"] for a in release.get("assets", [])}

def download_asset(api_url, dest):
    req = urllib.request.Request(
        api_url,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/octet-stream",
            "User-Agent": "Ibadia-Vercel-Mirror",
        },
    )
    with urllib.request.urlopen(req, timeout=120) as resp, open(dest, "wb") as out:
        while True:
            chunk = resp.read(65536)
            if not chunk:
                break
            out.write(chunk)

if "version.json" in assets and "Ibadia.apk" in assets:
    download_asset(assets["version.json"], "build/web/downloads/version.json")
    download_asset(assets["Ibadia.apk"], "build/web/downloads/Ibadia.apk")
    with open("build/web/downloads/version.json", "r", encoding="utf-8") as f:
        meta = json.load(f)
    meta["apkUrl"] = f"{web_url}/downloads/Ibadia.apk"
    with open("build/web/downloads/version.json", "w", encoding="utf-8") as f:
        json.dump(meta, f, indent=2)
    print("Mirrored Ibadia.apk and version.json to build/web/downloads/")
else:
    print("Release assets not found for mirroring; skipping.")
PY
  fi
else
  echo "Mirroring public version.json from GitHub Releases into build/web/downloads/..."
  if curl -fsSL --max-time 20 "${MANIFEST_URL}" -o /tmp/gh_version.json; then
    python3 - <<'PY' /tmp/gh_version.json build/web/downloads/version.json "${APK_URL}"
import json, sys
src, dest, apk_url = sys.argv[1], sys.argv[2], sys.argv[3]
with open(src, "r", encoding="utf-8") as f:
    meta = json.load(f)
if isinstance(meta, dict) and int(meta.get("buildNumber") or 0) > 0:
    meta.setdefault("apkUrl", apk_url)
    with open(dest, "w", encoding="utf-8") as out:
        json.dump(meta, out, indent=2)
    print(f"Mirrored version.json (build #{meta.get('buildNumber')}) to {dest}")
else:
    print("Downloaded version.json missing valid buildNumber; skipping.")
PY
    if [ "${MIRROR_APK}" = "true" ]; then
      echo "MIRROR_APK_ON_VERCEL=true: mirroring public Ibadia.apk..."
      if curl -fsSL --max-time 120 "${APK_URL}" -o build/web/downloads/Ibadia.apk; then
        python3 - <<'PY' build/web/downloads/version.json "${WEB_URL}"
import json, sys
path, web_url = sys.argv[1], sys.argv[2].rstrip("/")
with open(path, "r", encoding="utf-8") as f:
    meta = json.load(f)
meta["apkUrl"] = f"{web_url}/downloads/Ibadia.apk"
with open(path, "w", encoding="utf-8") as f:
    json.dump(meta, f, indent=2)
PY
      else
        rm -f build/web/downloads/Ibadia.apk
      fi
    fi
  else
    echo "Could not fetch public version.json; skipping mirror."
  fi
fi

