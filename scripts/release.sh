#!/usr/bin/env bash
set -euo pipefail

# Build, sign with Developer ID, notarize via Xcode, update appcast.xml,
# and publish a GitHub release for Heartbeat.
#
# Usage:
#   scripts/release.sh [notes]
#
# Reads MARKETING_VERSION and CURRENT_PROJECT_VERSION from Heartbeat.xcodeproj.

REPO="aaronarich/heartbeat"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

NOTES="${1:-}"
BUILD_DIR="$ROOT/build"
ARCHIVE_PATH="$BUILD_DIR/Heartbeat.xcarchive"
EXPORT_DIR="$BUILD_DIR/notarized"

VERSION=$(python3 -c 'import re; s=open("Heartbeat.xcodeproj/project.xcproj").read(); print(re.search(r"\"MARKETING_VERSION\": \"([^\"]+)\"", s).group(1))')
BUILD=$(python3 -c 'import re; s=open("Heartbeat.xcodeproj/project.xcproj").read(); print(re.search(r"\"CURRENT_PROJECT_VERSION\": \"([^\"]+)\"", s).group(1))')
TAG="v${VERSION}"
ZIP_NAME="Heartbeat-${VERSION}.zip"
ZIP_PATH="$BUILD_DIR/${ZIP_NAME}"

echo "==> Archiving Heartbeat ${VERSION} (build ${BUILD})..."
rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR" "$ZIP_PATH"
xcodebuild \
  -project Heartbeat.xcodeproj \
  -scheme Heartbeat \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR" \
  -archivePath "$ARCHIVE_PATH" \
  archive \
  -allowProvisioningUpdates

echo "==> Uploading archive to Apple Notary Service..."
xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$BUILD_DIR/notarize-upload" \
  -exportOptionsPlist Config/ExportOptions-Notarize.plist \
  -allowProvisioningUpdates

echo "==> Waiting for notarization to complete..."
APP_PATH=$(find "$ARCHIVE_PATH/Submissions" -maxdepth 2 -name "Heartbeat.app" | head -n 1)
if [ -z "$APP_PATH" ]; then
  echo "Could not find submitted Heartbeat.app inside $ARCHIVE_PATH/Submissions" >&2
  exit 1
fi
for i in $(seq 1 40); do
  if xcrun stapler staple "$APP_PATH" 2>/dev/null; then
    break
  fi
  if [ "$i" -eq 40 ]; then
    echo "Timed out waiting for Apple notarization." >&2
    exit 1
  fi
  echo "    still processing... (${i}/40)"
  sleep 15
done

echo "==> Verifying signature and Gatekeeper assessment..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"
spctl --assess --type execute --verbose=2 "$APP_PATH"

echo "==> Creating ${ZIP_NAME}..."
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$ZIP_PATH"

SIGN_UPDATE="$BUILD_DIR/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
echo "==> Signing ${ZIP_NAME} with Sparkle EdDSA key..."
SIG_ATTRS=$("$SIGN_UPDATE" "$ZIP_PATH")
PUB_DATE=$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")
DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG}/${ZIP_NAME}"

echo "==> Updating appcast.xml..."
python3 - "$VERSION" "$BUILD" "$PUB_DATE" "$DOWNLOAD_URL" "$SIG_ATTRS" <<'PY'
import sys, xml.etree.ElementTree as ET, os, re

version, build, pub_date, url, sig_attrs = sys.argv[1:]
m_sig = re.search(r'sparkle:edSignature="([^"]+)"', sig_attrs)
m_len = re.search(r'length="([^"]+)"', sig_attrs)
if not m_sig or not m_len:
    raise SystemExit(f"Could not parse sign_update output: {sig_attrs}")
sig, length = m_sig.group(1), m_len.group(1)

item_xml = f"""    <item>
      <title>Version {version}</title>
      <pubDate>{pub_date}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <enclosure url="{url}" {sig_attrs} type="application/octet-stream"/>
    </item>"""

path = "appcast.xml"
if os.path.exists(path):
    content = open(path).read()
    # Replace existing entry for same build or prepend to channel
    content = re.sub(
        rf'\s*<item>.*?<sparkle:version>{re.escape(build)}</sparkle:version>.*?</item>',
        '',
        content,
        flags=re.S,
    )
    content = content.replace("    <!-- items -->", f"    <!-- items -->\n{item_xml}", 1)
else:
    content = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Heartbeat Updates</title>
    <link>https://github.com/aaronarich/heartbeat</link>
    <description>Most recent changes with links to updates.</description>
    <language>en</language>
    <!-- items -->
{item_xml}
  </channel>
</rss>
"""

open(path, "w").write(content)
PY

echo "==> Publishing GitHub release ${TAG}..."
gh release create "$TAG" "$ZIP_PATH" \
  --title "Heartbeat ${VERSION}" \
  --notes "${NOTES:-Heartbeat ${VERSION} (signed, notarized, with automatic updates via Sparkle).}"

echo "==> Done! Remember to commit and push appcast.xml if you haven't already."
