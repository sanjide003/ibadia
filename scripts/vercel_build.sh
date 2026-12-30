#!/usr/bin/env bash
set -euo pipefail

cleanup() {
  python3 scripts/prepare_flavor.py restore >/dev/null 2>&1 || true
}
trap cleanup EXIT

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
WEB_URL_TRIM="${WEB_URL%/}"
RELEASE_BASE="https://github.com/${REPO_SLUG}/releases/download/latest"
RAW_VER=$(grep -E '^version:' pubspec.yaml | awk '{print $2}')
APP_VER="${RAW_VER%%+*}"
BUILD_NUM="${APP_BUILD_NUMBER:-${RAW_VER#*+}}"
COMMIT_SHA="${VERCEL_GIT_COMMIT_SHA:-}"

# Comma-separated list of flavors to build into subpaths on this Vercel site.
# Override WEB_FLAVORS in Vercel env vars (e.g. WEB_FLAVORS=full,quran) if build time is tight.
WEB_FLAVORS_RAW="${WEB_FLAVORS:-full,quran,tajweed,anyfile,whiteboard,arabi-malayalam}"
IFS=',' read -r -a FLAVOR_LIST <<< "${WEB_FLAVORS_RAW}"

flutter --version

STAGE_DIR="dist_web_stage"
rm -rf "${STAGE_DIR}"
mkdir -p "${STAGE_DIR}"

for raw_flavor in "${FLAVOR_LIST[@]}"; do
  FLAVOR=$(echo "${raw_flavor}" | xargs)
  [ -z "${FLAVOR}" ] && continue

  ENTRYPOINT=$(python3 scripts/prepare_flavor.py info --flavor "${FLAVOR}" --field entrypoint)
  SUBPATH=$(python3 scripts/prepare_flavor.py info --flavor "${FLAVOR}" --field subpath)
  BASE_HREF=$(python3 scripts/prepare_flavor.py info --flavor "${FLAVOR}" --field base_href)
  APK_NAME=$(python3 scripts/prepare_flavor.py info --flavor "${FLAVOR}" --field apk_name)
  APK_URL="${RELEASE_BASE}/${APK_NAME}"
  if [ "${FLAVOR}" = "full" ] && [ -n "${ANDROID_APK_URL:-}" ]; then
    APK_URL="${ANDROID_APK_URL}"
  fi
  MANIFEST_URL="${UPDATE_MANIFEST_URL:-${RELEASE_BASE}/version.json}"

  echo "============================================================"
  echo "Building Web PWA flavor: ${FLAVOR} (target=${ENTRYPOINT}, base-href=${BASE_HREF})"
  echo "============================================================"

  python3 scripts/prepare_flavor.py pubspec --flavor "${FLAVOR}"
  flutter pub get
  flutter build web --release \
    -t "${ENTRYPOINT}" \
    --base-href="${BASE_HREF}" \
    --dart-define=IBADIA_FLAVOR="${FLAVOR}" \
    --dart-define=QURAN_API_KEY="${QURAN_API_KEY:-}" \
    --dart-define=WEB_APP_URL="${WEB_URL_TRIM}" \
    --dart-define=ANDROID_APK_URL="${APK_URL}" \
    --dart-define=UPDATE_MANIFEST_URL="${MANIFEST_URL}" \
    --dart-define=APP_BUILD_NUMBER="${BUILD_NUM}" \
    --dart-define=APP_COMMIT="${COMMIT_SHA}"

  if [ -z "${SUBPATH}" ]; then
    DEST_DIR="${STAGE_DIR}"
    mkdir -p "${DEST_DIR}"
    cp -a build/web/. "${DEST_DIR}/"
  else
    DEST_DIR="${STAGE_DIR}/${SUBPATH}"
    rm -rf "${DEST_DIR}"
    mkdir -p "${DEST_DIR}"
    cp -a build/web/. "${DEST_DIR}/"
  fi

  python3 scripts/prepare_flavor.py web --flavor "${FLAVOR}" --out-dir "${DEST_DIR}"
  python3 scripts/prepare_flavor.py restore
done

rm -rf build/web
mv "${STAGE_DIR}" build/web

FULL_APK_URL="${ANDROID_APK_URL:-${RELEASE_BASE}/Ibadia.apk}"
FULL_MANIFEST_URL="${UPDATE_MANIFEST_URL:-${RELEASE_BASE}/version.json}"
VERSIONS_CATALOG_URL="${RELEASE_BASE}/versions.json"

cat > build/web/app_version.json <<EOF
{
  "version": "${APP_VER}",
  "buildNumber": ${BUILD_NUM},
  "commit": "${COMMIT_SHA}",
  "apkUrl": "${FULL_APK_URL}",
  "flavors": "${WEB_FLAVORS_RAW}",
  "updatedAt": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
EOF

# Mirror Android release version.json + unified versions.json catalog under /downloads/
GH_AUTH="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
MIRROR_APK="${MIRROR_APK_ON_VERCEL:-false}"
mkdir -p build/web/downloads

if [ -n "${GH_AUTH}" ]; then
  echo "Mirroring latest Android release metadata (with auth) into build/web/downloads/..."
  RELEASE_JSON=$(curl -fsSL -H "Authorization: Bearer ${GH_AUTH}" -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/${REPO_SLUG}/releases/tags/latest" || true)
  if [ -n "${RELEASE_JSON}" ]; then
    python3 - <<'PY' "${RELEASE_JSON}" "${GH_AUTH}" "${WEB_URL_TRIM}" "${MIRROR_APK}"
import json, sys, urllib.request

release = json.loads(sys.argv[1])
token = sys.argv[2]
web_url = sys.argv[3].rstrip("/")
mirror_apk = sys.argv[4].lower() == "true"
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

if "version.json" in assets:
    download_asset(assets["version.json"], "build/web/downloads/version.json")
    if mirror_apk and "Ibadia.apk" in assets:
        download_asset(assets["Ibadia.apk"], "build/web/downloads/Ibadia.apk")
        with open("build/web/downloads/version.json", "r", encoding="utf-8") as f:
            meta = json.load(f)
        meta["apkUrl"] = f"{web_url}/downloads/Ibadia.apk"
        with open("build/web/downloads/version.json", "w", encoding="utf-8") as f:
            json.dump(meta, f, indent=2)
    print("Mirrored version.json to build/web/downloads/")

if "versions.json" in assets:
    download_asset(assets["versions.json"], "build/web/downloads/versions.json")
    print("Mirrored versions.json catalog to build/web/downloads/")
PY
  fi
else
  echo "Mirroring public version.json and versions.json from GitHub Releases..."
  if curl -fsSL --max-time 20 "${FULL_MANIFEST_URL}" -o /tmp/gh_version.json; then
    python3 - <<'PY' /tmp/gh_version.json build/web/downloads/version.json "${FULL_APK_URL}"
import json, sys
src, dest, apk_url = sys.argv[1], sys.argv[2], sys.argv[3]
with open(src, "r", encoding="utf-8") as f:
    meta = json.load(f)
if isinstance(meta, dict) and int(meta.get("buildNumber") or 0) > 0:
    meta.setdefault("apkUrl", apk_url)
    with open(dest, "w", encoding="utf-8") as out:
        json.dump(meta, out, indent=2)
    print(f"Mirrored version.json (build #{meta.get('buildNumber')}) to {dest}")
PY
    if [ "${MIRROR_APK}" = "true" ]; then
      if curl -fsSL --max-time 120 "${FULL_APK_URL}" -o build/web/downloads/Ibadia.apk; then
        python3 - <<'PY' build/web/downloads/version.json "${WEB_URL_TRIM}"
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

  if curl -fsSL --max-time 20 "${VERSIONS_CATALOG_URL}" -o /tmp/gh_versions.json; then
    python3 - <<'PY' /tmp/gh_versions.json build/web/downloads/versions.json
import json, sys
src, dest = sys.argv[1], sys.argv[2]
with open(src, "r", encoding="utf-8") as f:
    data = json.load(f)
if isinstance(data, dict) and isinstance(data.get("apps"), dict):
    with open(dest, "w", encoding="utf-8") as out:
        json.dump(data, out, indent=2)
    print(f"Mirrored versions.json ({len(data['apps'])} apps) to {dest}")
PY
  else
    echo "Could not fetch public versions.json; skipping catalog mirror."
  fi
fi

echo "Multi-PWA Vercel build complete for flavors: ${WEB_FLAVORS_RAW}"
