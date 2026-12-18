#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
project="$(cd .. && pwd -P)"
# Keep compiler modules outside the project. Run fixtures on the project volume.
scratch="$(mktemp -d "${TMPDIR:-/private/tmp}/GlubbyBuild.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
fixtures="$(mktemp -d "$project/.GlubbyTests.XXXXXXXX")"
trap 'rm -rf -- "$scratch" "$fixtures"' EXIT
mkdir "$scratch/modules"
compiler=(swiftc -suppress-warnings -module-cache-path "$scratch/modules")
shared=(Library.swift Analysis.swift Model.swift Views.swift Navigation.swift -framework AVKit)
"${compiler[@]}" -D TESTING "${shared[@]}" MovieFixture.swift Tests.swift -o "$scratch/Tests"
"$scratch/Tests" "$fixtures"
app="$project/Glubby Photos.app"
mkdir -p "$app/Contents/"{Resources,MacOS}
"${compiler[@]}" -O "${shared[@]}" App.swift -o "$app/Contents/MacOS/GlubbyPhotos"
cp Info.plist "$app/Contents/"
if [[ "${1:-}" == portable ]]; then
  rm -f -- "$app/Contents/Resources/Project.txt"
else
  printf '%s' "$project" > "$app/Contents/Resources/Project.txt"
fi
cp Glubby.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
if [[ "${1:-}" == install ]]; then
  dest="$HOME/Applications/Glubby Photos.app"
  if pgrep -x GlubbyPhotos >/dev/null; then echo "Quit Glubby Photos before updating."; exit 1; fi
  if [[ -e "$dest" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist")" != local.glubby.photos ]]; then exit 1; fi
  mkdir -p "$HOME/Applications"
  ditto "$app" "$dest"
  codesign --verify --deep --strict "$dest"
fi
