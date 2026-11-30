#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$script_dir/../.." && pwd)"
if [[ "$(uname -sm)" != "Darwin arm64" ]]; then
    printf '%s\n' 'Building this app requires an Apple Silicon Mac.' >&2
    exit 1
fi
output_dir="${1:?Output directory required}"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

fetch() {
    local url="$1" destination="$2" checksum="$3"
    curl --fail --location --silent --show-error --retry 3 "$url" -o "$stage/$destination"
    (cd "$stage" && printf '%s  %s\n' "$checksum" "$destination" | shasum -a 256 -c -)
}

spotdl_release=https://github.com/spotDL/spotify-downloader/releases/download/v4.6.0
deno_release=https://github.com/denoland/deno/releases/download/v2.9.8
ffmpeg_release=https://github.com/dfloresc/ffmpeg-macos-builds/releases/download/v9.0.1-1
ffmpeg_dir=ffmpeg-9.0.1-1-lgpl-macos-arm64

fetch "$spotdl_release/spotdl-4.6.0-darwin" spotdl 957bb335e773ab67fc7a65574b0465ad828849944025a84cdfc9466a4336e3bb
fetch "$deno_release/deno-aarch64-apple-darwin.zip" deno.zip 9f0bf660393da2eaff044cdc7444cb08c73f235849b61d224d825a194ce7c98e
fetch "$ffmpeg_release/$ffmpeg_dir.tar.xz" ffmpeg.tar.xz d0ea5ea43a5adfa5d01d4137c9e5a61728b800a812f12917a26fd7af0c14c03a
tar -xf "$stage/ffmpeg.tar.xz" -C "$stage"
unzip -p "$stage/deno.zip" deno > "$stage/deno"

volume="$stage/volume"
app="$volume/spotDL.app"
bin="$app/Contents/MacOS"
frameworks="$app/Contents/Frameworks"
resources="$app/Contents/Resources"
mkdir -p "$bin" "$resources/Lisenser"
install -m 755 "$stage/spotdl" "$stage/deno" "$bin/"
install -m 755 "$stage/$ffmpeg_dir/bin/ffmpeg" "$stage/$ffmpeg_dir/bin/ffprobe" "$bin/"
cp -RP "$stage/$ffmpeg_dir/lib" "$frameworks"
cp -R "$stage/$ffmpeg_dir/LICENSES" "$resources/Lisenser/FFmpeg"
install -m 644 "$stage/$ffmpeg_dir/BUILDINFO.txt" "$resources/Lisenser/FFmpeg/BUILDINFO.txt"
install -m 644 "$repo_root/LICENSE" "$resources/Lisenser/spotDL.txt"
curl -fsSL --retry 3 https://raw.githubusercontent.com/denoland/deno/v2.9.8/LICENSE.md -o "$resources/Lisenser/Deno.txt"
install -m 644 "$script_dir/Info.plist" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
xcrun swiftc -target arm64-apple-macosx12.0 -O -framework AppKit "$script_dir/Launcher.swift" -o "$bin/Launcher"

icon_png="$repo_root/spotdl/web/static/assets/favicon_package_v0.16/android-chrome-512x512.png"
icon_set="$stage/spotDL.iconset"
mkdir "$icon_set"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$icon_png" --out "$icon_set/icon_${size}x${size}.png" >/dev/null
    pixels=$((size * 2))
    sips -z "$pixels" "$pixels" "$icon_png" --out "$icon_set/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icon_set" -o "$resources/spotDL.icns"

for executable in "$bin/ffmpeg" "$bin/ffprobe"; do
    install_name_tool -rpath @executable_path/../lib @executable_path/../Frameworks "$executable"
done
for library in "$frameworks"/*.dylib; do
    if [[ ! -L "$library" ]]; then
        codesign --force --sign - "$library"
    fi
done
for executable in "$bin/spotdl" "$bin/deno" "$bin/ffmpeg" "$bin/ffprobe"; do
    codesign --force --sign - "$executable"
done
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"

"$bin/spotdl" --version
"$bin/deno" --version
"$bin/ffmpeg" -v error -f lavfi -i sine=frequency=440 -t 0.1 -c:a libmp3lame "$stage/test.mp3"
"$bin/ffprobe" -v error -show_entries stream=codec_name -of csv=p=0 "$stage/test.mp3" | grep -Fx mp3
"$script_dir/check-web.sh" "$bin" "$stage/web-test"

mkdir "$stage/sources"
while read -r checksum name; do
    fetch "$ffmpeg_release/$name" "sources/$name" "$checksum"
done <<'SOURCES'
686616b7c69eb88d44459391ab25cac13b6647a3b288835c5784e71c1514a5c5 dav1d-1.5.4.tar.xz
cf38e0e28c7e5605942c4a77755349b0145804a397af37eb1fb4c77cb237f635 ffmpeg-9.0.1.tar.xz
3df5124d5ad3a98312ffd7ba6a9b36230e4f8a3e66d3ce0f425e336c32d216eb lame-4.0.tar.gz
ea08c38ecc078bc85bb1b691020e52b06250f1a81fe7ca5b624629225081af96 libaom-3.15.0.tar.gz
1020f184046187baa2985dbde38e0691f49c44088bca7a1842b0236c6081dc0a libvpx-1.17.0.tar.gz
6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1 opus-1.6.1.tar.gz
SOURCES
curl -fsSL --retry 3 https://github.com/dfloresc/ffmpeg-macos-builds/archive/e95a80ee4eeaf8bdb4f208ccbc1952eb79e0b08a.tar.gz -o "$stage/sources/ffmpeg-build-scripts.tar.gz"

ln -s /Applications "$volume/Programmer"
dmg="$output_dir/spotDL-macOS-Apple-Silicon.dmg"
hdiutil create -ov -srcfolder "$volume" -volname spotDL -format UDZO "$dmg"
hdiutil verify "$dmg"
(cd "$stage" && zip -q -r -0 "$output_dir/FFmpeg-9.0.1-kildekode.zip" sources)
unzip -tq "$output_dir/FFmpeg-9.0.1-kildekode.zip"
