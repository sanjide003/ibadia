#!/usr/bin/env python3
"""Build-time flavor preparation helper for Ibadia's 6 installable apps.

Supports:
  - Filtering pubspec.yaml assets/fonts temporarily (with safe backup & restore)
  - Patching Android applicationId, label, permissions, receivers & OpenCV/PDFBox mode
  - Generating per-subpath Web PWA manifest.json and index.html metadata
  - Querying flavor metadata fields from shell/CI workflows
"""

from __future__ import annotations

import argparse
import html
import json
import re
import shutil
import sys
from pathlib import Path
from typing import Dict, List

ROOT = Path(__file__).resolve().parent.parent
BACKUP_DIR = ROOT / ".flavor_backup"
BACKUP_PUBSPEC = BACKUP_DIR / "pubspec.yaml"

ALL_ASSETS = [
    "assets/branding/",
    "assets/data/ibadah/",
    "assets/audio/ibadah/",
    "assets/data/tajweed_ttq/",
]

COMMON_FONTS = [
    "PlusJakartaSans",
    "Amiri",
    "NotoSansMalayalam",
    "NotoSansArabic",
]

FLAVORS: Dict[str, dict] = {
    "full": {
        "id": "full",
        "entrypoint": "lib/main.dart",
        "display_name": "Ibadia",
        "short_name": "Ibadia",
        "subpath": "",
        "base_href": "/",
        "package_id": "com.ibadia.ibadia",
        "apk_name": "Ibadia.apk",
        "theme_color": "#065F46",
        "description": (
            "Ibadia — Offline-cached Quran, Prayer Times, Auto-Silent DND, "
            "Tajweed, AnyFile, Whiteboard, and Arabi-Malayalam."
        ),
        "needs_opencv": True,
        "needs_pdfbox": True,
        "is_full": True,
        "assets": ALL_ASSETS,
        "fonts": [
            "UthmanicHafs",
            "AmiriQuran",
            "IndoPakNastaleeq",
            "AlQalamQuranMajeed",
            "IbadiaArabiMalayalam",
            *COMMON_FONTS,
        ],
        "strip_permissions": [],
        "keep_file_intents": True,
        "keep_prayer_receivers": True,
    },
    "quran": {
        "id": "quran",
        "entrypoint": "lib/main_quran.dart",
        "display_name": "Ibadia Quran",
        "short_name": "Quran",
        "subpath": "quran",
        "base_href": "/quran/",
        "package_id": "com.ibadia.quran",
        "apk_name": "Ibadia-Quran.apk",
        "theme_color": "#065F46",
        "description": (
            "Ibadia Quran — Lightweight offline Quran reader with Mushaf & Verse "
            "modes, bookmarks, audio recitation, and PDF/PNG export."
        ),
        "needs_opencv": False,
        "needs_pdfbox": False,
        "is_full": False,
        "assets": ["assets/branding/"],
        "fonts": [
            "UthmanicHafs",
            "AmiriQuran",
            "IndoPakNastaleeq",
            "AlQalamQuranMajeed",
            *COMMON_FONTS,
        ],
        "strip_permissions": [
            "android.permission.CAMERA",
            "android.permission.MANAGE_EXTERNAL_STORAGE",
            "android.permission.READ_MEDIA_VIDEO",
            "android.permission.READ_MEDIA_AUDIO",
            "android.permission.READ_MEDIA_IMAGES",
            "android.permission.SCHEDULE_EXACT_ALARM",
            "android.permission.USE_EXACT_ALARM",
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.ACCESS_NOTIFICATION_POLICY",
            "android.permission.USE_FULL_SCREEN_INTENT",
        ],
        "keep_file_intents": False,
        "keep_prayer_receivers": False,
    },
    "tajweed": {
        "id": "tajweed",
        "entrypoint": "lib/main_tajweed.dart",
        "display_name": "Ibadia Tajweed",
        "short_name": "Tajweed",
        "subpath": "tajweed",
        "base_href": "/tajweed/",
        "package_id": "com.ibadia.tajweed",
        "apk_name": "Ibadia-Tajweed.apk",
        "theme_color": "#065F46",
        "description": (
            "Ibadia Tajweed — Tajweed Primer, interactive Makharij Atlas, "
            "and TTQ curriculum with audio guides."
        ),
        "needs_opencv": False,
        "needs_pdfbox": False,
        "is_full": False,
        "assets": ["assets/branding/", "assets/data/tajweed_ttq/"],
        "fonts": [
            "UthmanicHafs",
            "AmiriQuran",
            *COMMON_FONTS,
        ],
        "strip_permissions": [
            "android.permission.CAMERA",
            "android.permission.MANAGE_EXTERNAL_STORAGE",
            "android.permission.READ_MEDIA_VIDEO",
            "android.permission.READ_MEDIA_AUDIO",
            "android.permission.READ_MEDIA_IMAGES",
            "android.permission.SCHEDULE_EXACT_ALARM",
            "android.permission.USE_EXACT_ALARM",
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.ACCESS_NOTIFICATION_POLICY",
            "android.permission.USE_FULL_SCREEN_INTENT",
        ],
        "keep_file_intents": False,
        "keep_prayer_receivers": False,
    },
    "anyfile": {
        "id": "anyfile",
        "entrypoint": "lib/main_anyfile.dart",
        "display_name": "Ibadia AnyFile",
        "short_name": "AnyFile",
        "subpath": "anyfile",
        "base_href": "/anyfile/",
        "package_id": "com.ibadia.anyfile",
        "apk_name": "Ibadia-AnyFile.apk",
        "theme_color": "#065F46",
        "description": (
            "Ibadia AnyFile — PDF, Word, Excel, PowerPoint, Image editor, "
            "Document Scanner, Audio, and Video classroom studio."
        ),
        "needs_opencv": True,
        "needs_pdfbox": True,
        "is_full": False,
        "assets": ["assets/branding/"],
        "fonts": list(COMMON_FONTS),
        "strip_permissions": [
            "android.permission.SCHEDULE_EXACT_ALARM",
            "android.permission.USE_EXACT_ALARM",
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.ACCESS_NOTIFICATION_POLICY",
            "android.permission.USE_FULL_SCREEN_INTENT",
        ],
        "keep_file_intents": True,
        "keep_prayer_receivers": False,
    },
    "whiteboard": {
        "id": "whiteboard",
        "entrypoint": "lib/main_whiteboard.dart",
        "display_name": "Ibadia Whiteboard",
        "short_name": "Whiteboard",
        "subpath": "whiteboard",
        "base_href": "/whiteboard/",
        "package_id": "com.ibadia.whiteboard",
        "apk_name": "Ibadia-Whiteboard.apk",
        "theme_color": "#065F46",
        "description": (
            "Ibadia Whiteboard — Classroom whiteboard with freehand ink, "
            "handwriting input, image editing, and PNG export."
        ),
        "needs_opencv": False,
        "needs_pdfbox": False,
        "is_full": False,
        "assets": ["assets/branding/"],
        "fonts": ["IbadiaArabiMalayalam", *COMMON_FONTS],
        "strip_permissions": [
            "android.permission.CAMERA",
            "android.permission.MANAGE_EXTERNAL_STORAGE",
            "android.permission.READ_MEDIA_VIDEO",
            "android.permission.READ_MEDIA_AUDIO",
            "android.permission.READ_MEDIA_IMAGES",
            "android.permission.SCHEDULE_EXACT_ALARM",
            "android.permission.USE_EXACT_ALARM",
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.ACCESS_NOTIFICATION_POLICY",
            "android.permission.USE_FULL_SCREEN_INTENT",
        ],
        "keep_file_intents": False,
        "keep_prayer_receivers": False,
    },
    "arabi-malayalam": {
        "id": "arabi-malayalam",
        "entrypoint": "lib/main_arabi_malayalam.dart",
        "display_name": "Ibadia Arabi-Malayalam",
        "short_name": "Arabi-Mal",
        "subpath": "arabi-malayalam",
        "base_href": "/arabi-malayalam/",
        "package_id": "com.ibadia.arabimalayalam",
        "apk_name": "Ibadia-ArabiMalayalam.apk",
        "theme_color": "#065F46",
        "description": (
            "Ibadia Arabi-Malayalam — Arabi-Malayalam converter, script studio, "
            "and shareable PNG card creator."
        ),
        "needs_opencv": False,
        "needs_pdfbox": False,
        "is_full": False,
        "assets": ["assets/branding/"],
        "fonts": ["IbadiaArabiMalayalam", *COMMON_FONTS],
        "strip_permissions": [
            "android.permission.CAMERA",
            "android.permission.MANAGE_EXTERNAL_STORAGE",
            "android.permission.READ_MEDIA_VIDEO",
            "android.permission.READ_MEDIA_AUDIO",
            "android.permission.READ_MEDIA_IMAGES",
            "android.permission.SCHEDULE_EXACT_ALARM",
            "android.permission.USE_EXACT_ALARM",
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.ACCESS_NOTIFICATION_POLICY",
            "android.permission.USE_FULL_SCREEN_INTENT",
        ],
        "keep_file_intents": False,
        "keep_prayer_receivers": False,
    },
}


def get_flavor(flavor_id: str) -> dict:
    key = flavor_id.strip().lower()
    if key not in FLAVORS:
        raise SystemExit(
            f"Unknown flavor '{flavor_id}'. Valid flavors: {', '.join(FLAVORS.keys())}"
        )
    return FLAVORS[key]


def cmd_info(flavor_id: str, field: str) -> None:
    spec = get_flavor(flavor_id)
    if field not in spec:
        raise SystemExit(f"Unknown field '{field}' for flavor '{flavor_id}'")
    val = spec[field]
    if isinstance(val, bool):
        print("true" if val else "false")
    elif isinstance(val, list):
        print(",".join(val))
    else:
        print(val)


def filter_pubspec_text(text: str, allowed_assets: List[str], allowed_fonts: List[str]) -> str:
    """Filter flutter.assets and flutter.fonts blocks cleanly without external YAML deps."""
    lines = text.splitlines()
    out: List[str] = []
    i = 0
    in_flutter = False
    section = ""
    keep_font_entry = True

    while i < len(lines):
        line = lines[i]
        stripped = line.strip()

        if re.match(r"^flutter:\s*$", line):
            in_flutter = True
            section = ""
            out.append(line)
            i += 1
            continue

        if in_flutter and line and not line.startswith(" "):
            in_flutter = False
            section = ""

        if in_flutter:
            if re.match(r"^  assets:\s*$", line):
                section = "assets"
                out.append(line)
                i += 1
                continue
            if re.match(r"^  fonts:\s*$", line):
                section = "fonts"
                out.append(line)
                i += 1
                continue
            if re.match(r"^  [a-zA-Z_]", line):
                section = ""
                out.append(line)
                i += 1
                continue

            if section == "assets":
                m = re.match(r"^    -\s+(.+?)\s*$", line)
                if m:
                    asset_path = m.group(1).strip().strip("'\"")
                    if asset_path in allowed_assets:
                        out.append(line)
                    i += 1
                    continue

            if section == "fonts":
                m_fam = re.match(r"^    -\s+family:\s+(.+?)\s*$", line)
                if m_fam:
                    fam = m_fam.group(1).strip().strip("'\"")
                    keep_font_entry = fam in allowed_fonts
                    if keep_font_entry:
                        out.append(line)
                    i += 1
                    continue
                if stripped and line.startswith("      "):
                    if keep_font_entry:
                        out.append(line)
                    i += 1
                    continue

        out.append(line)
        i += 1

    return "\n".join(out) + "\n"


def cmd_pubspec(flavor_id: str) -> None:
    spec = get_flavor(flavor_id)
    pubspec_path = ROOT / "pubspec.yaml"
    if not pubspec_path.exists():
        raise SystemExit("pubspec.yaml not found")

    if not BACKUP_PUBSPEC.exists():
        BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        shutil.copy2(pubspec_path, BACKUP_PUBSPEC)

    original = BACKUP_PUBSPEC.read_text(encoding="utf-8")
    if spec["is_full"]:
        pubspec_path.write_text(original, encoding="utf-8")
        print("[prepare_flavor] pubspec.yaml restored for full flavor.")
        return

    filtered = filter_pubspec_text(original, spec["assets"], spec["fonts"])
    pubspec_path.write_text(filtered, encoding="utf-8")
    print(
        f"[prepare_flavor] Filtered pubspec.yaml for '{flavor_id}': "
        f"assets={spec['assets']} fonts={spec['fonts']}"
    )


def cmd_restore() -> None:
    pubspec_path = ROOT / "pubspec.yaml"
    if BACKUP_PUBSPEC.exists():
        shutil.copy2(BACKUP_PUBSPEC, pubspec_path)
        shutil.rmtree(BACKUP_DIR, ignore_errors=True)
        print("[prepare_flavor] Restored original pubspec.yaml.")
    else:
        print("[prepare_flavor] No backup to restore.")


def cmd_android(flavor_id: str) -> None:
    spec = get_flavor(flavor_id)

    # 1. Patch android/app/build.gradle.kts
    gradle_path = ROOT / "android" / "app" / "build.gradle.kts"
    if not gradle_path.exists():
        raise SystemExit("android/app/build.gradle.kts not found")

    g_text = gradle_path.read_text(encoding="utf-8")

    # Keep namespace = "com.ibadia.ibadia" intact; update applicationId only!
    pkg_id = spec["package_id"]
    if re.search(r'applicationId\s*=\s*"[^"]+"', g_text):
        g_text = re.sub(
            r'applicationId\s*=\s*"[^"]+"',
            f'applicationId = "{pkg_id}"',
            g_text,
            count=1,
        )
    else:
        raise SystemExit("Could not locate applicationId in android/app/build.gradle.kts")

    # Use implementation() when bundled, compileOnly() when excluded so
    # MainActivity.kt compiles unchanged with ZERO OpenCV/PDFBox bytes in APK!
    pdfbox_cfg = "implementation" if spec["needs_pdfbox"] else "compileOnly"
    opencv_cfg = "implementation" if spec["needs_opencv"] else "compileOnly"

    # Strip any prior injected lines first for idempotency
    g_text = re.sub(
        r'^\s*(implementation|compileOnly)\("com\.tom-roush:pdfbox-android:[^"]+"\)\s*\n',
        "",
        g_text,
        flags=re.MULTILINE,
    )
    g_text = re.sub(
        r'^\s*(implementation|compileOnly)\("org\.opencv:opencv:[^"]+"\)\s*\n',
        "",
        g_text,
        flags=re.MULTILINE,
    )

    deps_lines = (
        f'    {pdfbox_cfg}("com.tom-roush:pdfbox-android:2.0.27.0")\n'
        f'    {opencv_cfg}("org.opencv:opencv:4.14.0")\n'
    )
    if "dependencies {" in g_text:
        g_text = g_text.replace("dependencies {\n", "dependencies {\n" + deps_lines, 1)
    else:
        g_text = g_text + "\ndependencies {\n" + deps_lines + "}\n"

    if spec["needs_opencv"] and "libc++_shared.so" not in g_text:
        packaging_block = (
            '\n    packaging {\n'
            '        jniLibs.pickFirsts.add("**/libc++_shared.so")\n'
            '    }\n'
        )
        g_text, p_count = re.subn(
            r"(^android\s*\{)",
            r"\1" + packaging_block,
            g_text,
            count=1,
            flags=re.MULTILINE,
        )
        if p_count != 1:
            print("[prepare_flavor] Warning: android { block not found for packaging block")

    if "proguard-rules.pro" not in g_text:
        proguard_block = (
            '\n            proguardFiles(\n'
            '                getDefaultProguardFile("proguard-android-optimize.txt"),\n'
            '                "proguard-rules.pro"\n'
            '            )'
        )
        g_text, count = re.subn(
            r"(buildTypes\s*\{[\s\S]*?release\s*\{)",
            r"\1" + proguard_block,
            g_text,
            count=1,
        )
        if count != 1:
            raise SystemExit(
                f"Failed to inject proguardFiles into release buildType (matched {count})"
            )

    gradle_path.write_text(g_text, encoding="utf-8")
    print(
        f"[prepare_flavor] Patched build.gradle.kts: applicationId={pkg_id}, "
        f"pdfbox={pdfbox_cfg}, opencv={opencv_cfg}"
    )

    # 2. Patch android/app/src/main/AndroidManifest.xml
    manifest_path = ROOT / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
    if not manifest_path.exists():
        raise SystemExit("android/app/src/main/AndroidManifest.xml not found")

    m_text = manifest_path.read_text(encoding="utf-8")

    escaped_label = html.escape(spec["display_name"], quote=True)
    m_text = re.sub(
        r'android:label="Ibadia"',
        f'android:label="{escaped_label}"',
        m_text,
        count=1,
    )

    # Strip unused permissions for standalone apps
    for perm in spec["strip_permissions"]:
        pattern = rf'\s*<uses-permission[^>]*android:name="{re.escape(perm)}"[^>]*/>'
        m_text = re.sub(pattern, "", m_text)

    if "android.permission.CAMERA" in spec["strip_permissions"]:
        m_text = re.sub(
            r'\s*<uses-feature[^>]*android:name="android\.hardware\.camera"[^>]*/>',
            "",
            m_text,
        )

    # Strip file-viewer intent filters on non-AnyFile standalone apps,
    # while ALWAYS preserving the ibadia-suite cross-app deep-link filter.
    if not spec["keep_file_intents"]:
        def _keep_or_drop_filter(match: re.Match[str]) -> str:
            block = match.group(0)
            if 'android:scheme="ibadia-suite"' in block:
                return block
            return ""
        m_text = re.sub(
            r'\s*<intent-filter>\s*<action android:name="android\.intent\.action\.VIEW"[\s\S]*?</intent-filter>',
            _keep_or_drop_filter,
            m_text,
        )

    # Strip Prayer alarm/widget receivers on non-full standalone apps
    if not spec["keep_prayer_receivers"]:
        prayer_receivers = [
            ".PrayerAlarmReceiver",
            ".PrayerDismissReceiver",
            ".PrayerBootReceiver",
            ".PrayerKahfReceiver",
            ".PrayerDndStartReceiver",
            ".PrayerDndEndReceiver",
            ".PrayerDndRestoreReceiver",
            ".PrayerHomeWidgetProvider",
        ]
        for rname in prayer_receivers:
            m_text = re.sub(
                rf'\s*<receiver[^>]*android:name="{re.escape(rname)}"[^>]*/>',
                "",
                m_text,
            )
            m_text = re.sub(
                rf'\s*<receiver[^>]*android:name="{re.escape(rname)}"[\s\S]*?</receiver>',
                "",
                m_text,
            )

    manifest_path.write_text(m_text, encoding="utf-8")
    print(f"[prepare_flavor] Patched AndroidManifest.xml for '{flavor_id}'.")


def cmd_web(flavor_id: str, out_dir: str) -> None:
    spec = get_flavor(flavor_id)
    target = Path(out_dir)
    if not target.exists():
        raise SystemExit(f"Web output directory not found: {target}")

    base_href = spec["base_href"]
    display_name = spec["display_name"]
    short_name = spec["short_name"]
    theme_color = spec["theme_color"]
    description = spec["description"]
    apk_name = spec["apk_name"]

    # 1. Write subpath-scoped manifest.json so browsers treat each app as a distinct PWA
    manifest_data = {
        "id": base_href,
        "name": display_name,
        "short_name": short_name,
        "start_url": base_href,
        "scope": base_href,
        "display": "standalone",
        "background_color": theme_color,
        "theme_color": theme_color,
        "description": description,
        "orientation": "any",
        "prefer_related_applications": False,
        "icons": [
            {
                "src": "icons/Icon-192.png",
                "sizes": "192x192",
                "type": "image/png",
                "purpose": "any",
            },
            {
                "src": "icons/Icon-512.png",
                "sizes": "512x512",
                "type": "image/png",
                "purpose": "any",
            },
            {
                "src": "icons/Icon-maskable-192.png",
                "sizes": "192x192",
                "type": "image/png",
                "purpose": "maskable",
            },
            {
                "src": "icons/Icon-maskable-512.png",
                "sizes": "512x512",
                "type": "image/png",
                "purpose": "maskable",
            },
        ],
    }
    manifest_path = target / "manifest.json"
    manifest_path.write_text(json.dumps(manifest_data, indent=2) + "\n", encoding="utf-8")

    # 2. Update built index.html metadata & splash screen
    index_path = target / "index.html"
    if index_path.exists():
        i_text = index_path.read_text(encoding="utf-8")
        esc_title = html.escape(display_name, quote=True)
        esc_desc = html.escape(description, quote=True)

        i_text = re.sub(r"<title>.*?</title>", f"<title>{esc_title}</title>", i_text, count=1)
        i_text = re.sub(
            r'<meta name="description" content="[^"]*">',
            f'<meta name="description" content="{esc_desc}">',
            i_text,
            count=1,
        )
        i_text = re.sub(
            r'<meta id="ibadia-theme-color" name="theme-color" content="[^"]*">',
            f'<meta id="ibadia-theme-color" name="theme-color" content="{theme_color}">',
            i_text,
            count=1,
        )
        i_text = re.sub(
            r'<meta property="og:title" content="[^"]*">',
            f'<meta property="og:title" content="{esc_title}">',
            i_text,
            count=1,
        )
        i_text = re.sub(
            r'<meta property="og:description" content="[^"]*">',
            f'<meta property="og:description" content="{esc_desc}">',
            i_text,
            count=1,
        )
        i_text = re.sub(
            r'<meta name="apple-mobile-web-app-title" content="[^"]*">',
            f'<meta name="apple-mobile-web-app-title" content="{esc_title}">',
            i_text,
            count=1,
        )
        i_text = re.sub(
            r'<div id="ibadia-splash-title">.*?</div>',
            f'<div id="ibadia-splash-title">{esc_title}</div>',
            i_text,
            count=1,
        )
        i_text = i_text.replace("background-color: #065F46;", f"background-color: {theme_color};")
        i_text = i_text.replace(
            "linear-gradient(180deg, #065F46 0%, #064E3B 100%)",
            f"linear-gradient(180deg, {theme_color} 0%, #064E3B 100%)",
        )
        i_text = i_text.replace("a.setAttribute('download', 'Ibadia.apk');", f"a.setAttribute('download', '{apk_name}');")
        index_path.write_text(i_text, encoding="utf-8")

    print(f"[prepare_flavor] Configured Web PWA metadata for '{flavor_id}' in {target}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Prepare Ibadia flavor builds.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_info = sub.add_parser("info")
    p_info.add_argument("--flavor", required=True)
    p_info.add_argument("--field", required=True)

    p_pub = sub.add_parser("pubspec")
    p_pub.add_argument("--flavor", required=True)

    sub.add_parser("restore")

    p_and = sub.add_parser("android")
    p_and.add_argument("--flavor", required=True)

    p_web = sub.add_parser("web")
    p_web.add_argument("--flavor", required=True)
    p_web.add_argument("--out-dir", required=True)

    args = parser.parse_args()
    if args.cmd == "info":
        cmd_info(args.flavor, args.field)
    elif args.cmd == "pubspec":
        cmd_pubspec(args.flavor)
    elif args.cmd == "restore":
        cmd_restore()
    elif args.cmd == "android":
        cmd_android(args.flavor)
    elif args.cmd == "web":
        cmd_web(args.flavor, args.out_dir)


if __name__ == "__main__":
    main()
