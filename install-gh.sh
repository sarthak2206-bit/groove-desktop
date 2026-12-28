#!/bin/bash
# Install the official arm64 GitHub CLI in Groove's private support directory.
set -euo pipefail
umask 077
test "$(uname -s)" = Darwin && test "$(uname -m)" = arm64 || exit 2
root="$HOME/Library/Application Support/Groove"
mkdir -p "$root"
test ! -L "$root" && test -O "$root" || exit 3
dest="$root/GitHubCLI"
if [[ -e "$dest" || -L "$dest" ]]; then
  echo 'Existing GitHubCLI path left untouched.' >&2
  exit 4
fi
work=$(mktemp -d "$root/.cli.XXXXXXXX")
trap 'rm -f "$work/archive.zip" "$work/checksums" "$work/gh" "$work/gh.sha256"; rmdir "$work" 2>/dev/null || true' EXIT
fetch() { /usr/bin/curl -fsSL --retry 2 --max-time 100 --proto '=https' --proto-redir '=https' "$@"; }
latest=$(fetch -o /dev/null -w '%{url_effective}' https://github.com/cli/cli/releases/latest)
[[ "$latest" =~ ^https://github\.com/cli/cli/releases/tag/v([0-9]+\.[0-9]+\.[0-9]+)$ ]] || exit 5
version=${BASH_REMATCH[1]}
base="https://github.com/cli/cli/releases/download/v$version"
package="gh_${version}_macOS_arm64"
echo "Downloading GitHub CLI $version"
fetch "$base/gh_${version}_checksums.txt" -o "$work/checksums"
fetch "$base/$package.zip" -o "$work/archive.zip"
sha=$(awk -v name="$package.zip" '$2 == name {print $1}' "$work/checksums")
[[ "$sha" =~ ^[0-9a-f]{64}$ ]] || exit 6
cd "$work"
echo "$sha  archive.zip" | shasum -a 256 -c -
unzip -p archive.zip "$package/bin/gh" > gh
chmod 700 gh
/usr/bin/codesign --verify --strict gh
shasum -a 256 gh > gh.sha256
./gh --version
rm -f archive.zip checksums
cd "$root"
mv -n "$work" "$dest"
trap - EXIT
echo "Installed at $dest/gh"
