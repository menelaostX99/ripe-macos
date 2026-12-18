#!/bin/sh
# Exercise the real installer in an isolated folder. Simulate macOS tools,
# including a failure between moving the old bundle and placing its replacement.
set -eu
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
dir="$root/Applications with spaces"
app="$dir/Ripe.app"
src="$root/build/Ripe.app"
mkdir -p "$root/bin" "$dir" "$src/Contents"
cp Support/Info.plist "$src/Contents/Info.plist"
echo new > "$src/version"
cat > "$root/bin/mv" <<'SH'
#!/bin/sh
case "$1" in
  */.ripe-install.*/Ripe.app) if [ "${FAIL:-}" = move ]; then exit 1; fi ;;
esac
exec /bin/mv "$@"
SH
if [ "$(uname -s)" != Darwin ]; then
  printf '%s\n' '#!/bin/sh' 'grep -q "<string>com.menelaostx99.ripe</string>" "$6" && echo com.menelaostx99.ripe' > "$root/bin/plutil"
fi
printf '%s\n' '#!/bin/sh' '[ "${FAIL:-}" != sign ]' > "$root/bin/codesign"
printf '%s\n' '#!/bin/sh' '[ "${FAIL:-}" != quit ]' > "$root/bin/osascript"
printf '%s\n' '#!/bin/sh' 'test -d "$1"' > "$root/bin/open"
chmod +x "$root/bin/"*
export PATH="$root/bin:$PATH"

install_test() {
  FAIL="$1" sh Support/install.sh "$src" "$dir"
}
must_fail() {
  if install_test "$1" >/dev/null 2>&1; then
    echo "Unexpected success for $1" >&2
    exit 1
  fi
}
echo unrelated > "$dir/Ripe.app.new"
echo unrelated > "$app"
must_fail file
test "$(cat "$app")" = unrelated
rm "$app"
ln -s "$src" "$app"
must_fail symlink
test -L "$app"
rm "$app"
mkdir -p "$app/Contents"
echo other > "$app/Contents/Info.plist"
must_fail unrelated
test "$(cat "$app/Contents/Info.plist")" = other
rm -r "$app"
install_test first
test "$(cat "$app/version")" = new
echo old > "$app/version"
for failure in sign quit move; do
  must_fail "$failure"
  test "$(cat "$app/version")" = old
done
install_test update
test "$(cat "$app/version")" = new
test "$(cat "$dir/Ripe.app.new")" = unrelated
test -z "$(find "$dir" -name '.ripe-install.*' -print)"
echo "Installer checks passed"
