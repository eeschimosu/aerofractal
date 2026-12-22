#!/usr/bin/env bash
cd "$(dirname "$0")"
source ./script/setup.sh

build_version="0.0.0-SNAPSHOT"
codesign_identity="aerofractal-codesign"
while test $# -gt 0; do
    case $1 in
        --build-version) build_version="$2"; shift 2;;
        --codesign-identity) codesign_identity="$2"; shift 2;;
        *) echo "Unknown option $1" > /dev/stderr; exit 1 ;;
    esac
done

#############
### BUILD ###
#############

./build-docs.sh --release
./build-shell-completion.sh

./generate.sh
./script/check-uncommitted-files.sh
./generate.sh --build-version "$build_version" --codesign-identity "$codesign_identity" --generate-git-hash

swift build -c release --arch arm64 --arch x86_64 --product aerofractal -Xswiftc -warnings-as-errors # CLI
# .build/apple/Products/Release on Swift 6.3, .build/out/Products/Release on 6.4
cli_bin_path="$(swift build -c release --arch arm64 --arch x86_64 --product aerofractal --show-bin-path)"

# todo: make xcodebuild use the same toolchain as swift
# toolchain="$(plutil -extract CFBundleIdentifier raw ~/Library/Developer/Toolchains/swift-6.1-RELEASE.xctoolchain/Info.plist)"
# xcodebuild -toolchain "$toolchain" \
# Unfortunately, Xcode 16 fails with:
#     2025-05-05 15:51:15.618 xcodebuild[4633:13690815] Writing error result bundle to /var/folders/s1/17k6s3xd7nb5mv42nx0sd0800000gn/T/ResultBundle_2025-05-05_15-51-0015.xcresult
#     xcodebuild: error: Could not resolve package dependencies:
#       <unknown>:0: warning: legacy driver is now deprecated; consider avoiding specifying '-disallow-use-new-driver'
#     <unknown>:0: error: unable to execute command: <unknown>

rm -rf .release && mkdir .release

cd ./xcode
    xcode_configuration="Release"
    xcode_sign_args=(ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_STYLE=Manual)
    if [[ "$codesign_identity" == "Developer ID Application:"* ]]; then
        xcode_sign_args+=("OTHER_CODE_SIGN_FLAGS=--timestamp")
        if [[ "$codesign_identity" =~ \(([A-Z0-9]{10})\)$ ]]; then
            xcode_sign_args+=("DEVELOPMENT_TEAM=${BASH_REMATCH[1]}")
        fi
    fi
    xcodebuild -version
    xcodebuild-pretty ../.release/xcodebuild.log clean build \
        -scheme AeroSpace \
        -destination "generic/platform=macOS" \
        -configuration "$xcode_configuration" \
        -derivedDataPath .xcode-build \
        "${xcode_sign_args[@]}"
cd -

git checkout .

cp -r "xcode/.xcode-build/Build/Products/$xcode_configuration/AeroFractal.app" .release
cp -r "$cli_bin_path/aerofractal" .release

################
### SIGN CLI ###
################

if [[ "$codesign_identity" == "Developer ID Application:"* ]]; then
    codesign --force --options runtime --timestamp -s "$codesign_identity" .release/aerofractal
    codesign --force --options runtime --timestamp --entitlements ./resources/AeroSpace.entitlements -s "$codesign_identity" .release/AeroFractal.app
else
    codesign --force -s "$codesign_identity" .release/aerofractal
fi

################
### VALIDATE ###
################

expected_layout=$(cat <<EOF
.release/AeroFractal.app
.release/AeroFractal.app/Contents
.release/AeroFractal.app/Contents/_CodeSignature
.release/AeroFractal.app/Contents/_CodeSignature/CodeResources
.release/AeroFractal.app/Contents/MacOS
.release/AeroFractal.app/Contents/MacOS/AeroFractal
.release/AeroFractal.app/Contents/Resources
.release/AeroFractal.app/Contents/Resources/default-config.toml
.release/AeroFractal.app/Contents/Resources/AppIcon.icns
.release/AeroFractal.app/Contents/Resources/Assets.car
.release/AeroFractal.app/Contents/Info.plist
.release/AeroFractal.app/Contents/PkgInfo
EOF
)

if test "$expected_layout" != "$(find .release/AeroFractal.app)"; then
    echo "!!! Expect/Actual layout don't match !!!"
    find .release/AeroFractal.app
    exit 1
fi

check-universal-binary() {
    if ! file "$1" | grep --fixed-string -q "Mach-O universal binary with 2 architectures: [x86_64:Mach-O 64-bit executable x86_64] [arm64"; then
        echo "$1 is not a universal binary"
        exit 1
    fi
}

check-contains-hash() {
    hash=$(git rev-parse HEAD)
    if ! strings "$1" | grep --fixed-string "$hash" > /dev/null; then
        echo "$1 doesn't contain $hash"
        exit 1
    fi
}

check-universal-binary .release/AeroFractal.app/Contents/MacOS/AeroFractal
check-universal-binary .release/aerofractal

check-contains-hash .release/AeroFractal.app/Contents/MacOS/AeroFractal
check-contains-hash .release/aerofractal

codesign --verify --deep --strict .release/AeroFractal.app
codesign --verify --strict .release/aerofractal

############
### PACK ###
############

mkdir -p ".release/AeroFractal-v$build_version/manpage" && cp .man/*.1 ".release/AeroFractal-v$build_version/manpage"
cp -r ./legal ".release/AeroFractal-v$build_version/legal"
cp -r .shell-completion ".release/AeroFractal-v$build_version/shell-completion"
cd .release
    mkdir -p "AeroFractal-v$build_version/bin" && cp -r aerofractal "AeroFractal-v$build_version/bin"
    cp -r AeroFractal.app "AeroFractal-v$build_version"
    zip -r "AeroFractal-v$build_version.zip" "AeroFractal-v$build_version"
cd -
