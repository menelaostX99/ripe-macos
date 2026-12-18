#!/bin/sh
# Run via make install. Keep both moves on the destination filesystem.
set -eu
source_app=${1:?source app required}
directory=${2:?installation directory required}
target="$directory/Ripe.app"
bundle=com.menelaostx99.ripe

check_bundle() {
  if [ -L "$1" ] || [ ! -d "$1" ] ||
     [ "$(plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist")" != "$bundle" ]; then
    echo "Expected a Ripe app at $1. No replacement made." >&2
    exit 1
  fi
}

check_bundle "$source_app"
stage=$(mktemp -d "$directory/.ripe-install.XXXXXXXX")
new="$stage/Ripe.app"
old="$stage/previous.app"
cleanup() {
  if [ -d "$old" ]; then
    if [ ! -e "$target" ] && [ ! -L "$target" ]; then
      mv "$old" "$target" || :
    fi
    if [ -d "$old" ]; then
      echo "Previous Ripe app preserved at $old" >&2
      return
    fi
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

cp -R "$source_app" "$new"
codesign --verify --deep --strict "$new"
if [ -e "$target" ] || [ -L "$target" ]; then
  check_bundle "$target"
  osascript -e 'if application id "com.menelaostx99.ripe" is running then tell application id "com.menelaostx99.ripe" to quit'
  mv "$target" "$old"
fi
mv "$new" "$target"
# The verified copy is now in place. Remove only our own backup.
if [ -d "$old" ]; then rm -rf "$old"; fi
echo "Installed $target"
open "$target"
