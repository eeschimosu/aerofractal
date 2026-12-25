#!/usr/bin/env bash
cd "$(dirname "$0")/.."
source ./script/setup.sh

build_version="1.0.0"
codesign_identity="${CODESIGN_IDENTITY:-}"
key_path="${ASC_KEY_PATH:-}"
key_id="${ASC_KEY_ID:-}"
issuer_path="${ASC_ISSUER_PATH:-}"
skip_build=0

while test $# -gt 0; do
    case $1 in
        --build-version) build_version="$2"; shift 2 ;;
        --codesign-identity) codesign_identity="$2"; shift 2 ;;
        --key-path) key_path="$2"; shift 2 ;;
        --key-id) key_id="$2"; shift 2 ;;
        --issuer-path) issuer_path="$2"; shift 2 ;;
        --skip-build) skip_build=1; shift 1 ;;
        *) echo "Unknown option $1" > /dev/stderr; exit 1 ;;
    esac
done

if test -z "$codesign_identity"; then
    echo "Missing --codesign-identity (or CODESIGN_IDENTITY env var)" > /dev/stderr
    exit 1
fi
if test -z "$key_path" || ! test -f "$key_path"; then
    echo "Missing App Store Connect API key file (--key-path / ASC_KEY_PATH)" > /dev/stderr
    exit 1
fi
if test -z "$key_id"; then
    echo "Missing App Store Connect key ID (--key-id / ASC_KEY_ID)" > /dev/stderr
    exit 1
fi
if test -z "$issuer_path" || ! test -f "$issuer_path"; then
    echo "Missing App Store Connect issuer file (--issuer-path / ASC_ISSUER_PATH)" > /dev/stderr
    exit 1
fi

issuer_id="$(tr -d '\r\n' < "$issuer_path")"
if test -z "$issuer_id"; then
    echo "Empty App Store Connect issuer file: $issuer_path" > /dev/stderr
    exit 1
fi

if test "$skip_build" -eq 0; then
    ./build-release.sh --build-version "$build_version" --codesign-identity "$codesign_identity"
else
    actual_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' .release/AeroFractal.app/Contents/Info.plist 2>/dev/null || true)"
    if test -n "$actual_version" && test "$actual_version" != "$build_version"; then
        echo "Version mismatch with --skip-build: .release/AeroFractal.app is '$actual_version', expected '$build_version'" > /dev/stderr
        exit 1
    fi
fi

app_path=".release/AeroFractal.app"
cli_path=".release/aerofractal"
dmg_path=".release/AeroFractal-v${build_version}.dmg"
app_zip_path=".release/AeroFractal-app-notarize.zip"
stage_dir=".release/dmg-stage"
mount_dir=".release/dmg-mount"

cleanup() {
    if /sbin/mount | grep -Fq "$mount_dir"; then
        /usr/bin/hdiutil detach "$mount_dir" -quiet || /usr/bin/hdiutil detach "$mount_dir" -force -quiet || true
    fi
    rm -rf "$stage_dir" "$mount_dir" "$app_zip_path"
}
trap cleanup EXIT

if ! test -d "$app_path" || ! test -f "$cli_path"; then
    echo "Expected $app_path and $cli_path to exist in .release/" > /dev/stderr
    exit 1
fi

echo "==> Verifying Developer ID signatures (hardened runtime + timestamp)"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app_path"
/usr/bin/codesign --verify --strict --verbose=2 "$cli_path"

echo "==> Notarizing AeroFractal.app (so the bundled .app carries its own stapled ticket)"
rm -f "$app_zip_path"
/usr/bin/ditto -c -k --keepParent "$app_path" "$app_zip_path"
/usr/bin/xcrun notarytool submit "$app_zip_path" \
    --key "$key_path" \
    --key-id "$key_id" \
    --issuer "$issuer_id" \
    --wait
/usr/bin/xcrun stapler staple "$app_path"
/usr/bin/xcrun stapler validate "$app_path"

echo "==> Refreshing release archive with stapled AeroFractal.app"
if test -d ".release/AeroFractal-v${build_version}"; then
    rm -rf ".release/AeroFractal-v${build_version}/AeroFractal.app"
    cp -R "$app_path" ".release/AeroFractal-v${build_version}/AeroFractal.app"
    rm -f ".release/AeroFractal-v${build_version}.zip"
    (cd .release && /usr/bin/zip -r -q "AeroFractal-v${build_version}.zip" "AeroFractal-v${build_version}")
fi

echo "==> Building DMG ($dmg_path)"
rm -rf "$stage_dir" "$dmg_path"
mkdir -p "$stage_dir/bin"
cp -R "$app_path" "$stage_dir/AeroFractal.app"
ln -s /Applications "$stage_dir/Applications"
cp "$cli_path" "$stage_dir/bin/aerofractal"
cp ./LICENSE.txt "$stage_dir/LICENSE.txt"

/usr/bin/hdiutil create \
    -volname "AeroFractal ${build_version}" \
    -srcfolder "$stage_dir" \
    -ov \
    -format UDZO \
    "$dmg_path"

echo "==> Signing DMG with Developer ID + timestamp"
/usr/bin/codesign --force --timestamp --sign "$codesign_identity" "$dmg_path"
/usr/bin/codesign --verify --strict --verbose=2 "$dmg_path"

echo "==> Notarizing & stapling DMG"
/usr/bin/xcrun notarytool submit "$dmg_path" \
    --key "$key_path" \
    --key-id "$key_id" \
    --issuer "$issuer_id" \
    --wait
/usr/bin/xcrun stapler staple "$dmg_path"

echo "==> Final Gatekeeper & stapler verification"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app_path"
/usr/sbin/spctl --assess --type exec -v "$app_path"
/usr/bin/xcrun stapler validate "$app_path"

/usr/bin/codesign --verify --strict --verbose=2 "$dmg_path"
/usr/sbin/spctl --assess --type open --context context:primary-signature -v "$dmg_path"
/usr/bin/xcrun stapler validate "$dmg_path"

echo "==> Mounting DMG read-only to verify inner AeroFractal.app"
mkdir -p "$mount_dir"
/usr/bin/hdiutil attach "$dmg_path" -mountpoint "$mount_dir" -nobrowse -readonly -quiet
/usr/bin/codesign --verify --deep --strict --verbose=2 "$mount_dir/AeroFractal.app"
/usr/sbin/spctl --assess --type exec -v "$mount_dir/AeroFractal.app"
/usr/bin/xcrun stapler validate "$mount_dir/AeroFractal.app"
/usr/bin/hdiutil detach "$mount_dir" -quiet

echo "==> Checksums"
/usr/bin/shasum -a 256 "$dmg_path"
if test -f ".release/AeroFractal-v${build_version}.zip"; then
    /usr/bin/shasum -a 256 ".release/AeroFractal-v${build_version}.zip"
fi
echo "==> Done: $dmg_path is Developer-ID signed, notarized, stapled, and verified."
