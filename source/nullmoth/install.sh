#!/bin/bash
# install.sh [--prefix DIR] : install NullMoth ARM (nm-arm) from this unpacked package.
#
# Default prefix /Library/NullMoth/arm, which needs root; files are owned root:wheel and not writable by others.
# --prefix installs elsewhere (for testing); as a normal user the files stay owned by that user.
# Every file is checked against SHA256SUMS first (strict: a missing, extra, or changed file stops the install),
# the new tree is staged beside the old one and swapped in, then checked again in place.
set -u
PKG=$(cd "$(dirname "$0")" && pwd)
PREFIX=/Library/NullMoth/arm
while [ $# -gt 0 ]; do
  case $1 in
    --prefix) PREFIX=${2:?--prefix needs a directory}; shift 2 ;;
    -h|--help) /usr/bin/sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "install.sh: unknown argument $1" >&2; exit 2 ;;
  esac
done
case $PREFIX in /*) ;; *) echo "install.sh: --prefix must be an absolute path" >&2; exit 2 ;; esac
PREFIX=${PREFIX%/}
case $PREFIX in
  ""|/|/Library|/Library/NullMoth|/usr|/usr/local|/Applications|/Users|/System|/System/*|/bin|/sbin)
    echo "install.sh: refusing prefix $PREFIX" >&2; exit 2 ;;
esac
if [ "$PREFIX" = /Library/NullMoth/arm ] && [ "$(id -u)" != 0 ]; then
  echo "install.sh: installing to $PREFIX needs root (sudo)" >&2; exit 2
fi

verify() {   # verify <dir>: SHA256SUMS lists exactly the files present, and every one matches
  local d=$1 listed present
  [ -f "$d/SHA256SUMS" ] || { echo "install.sh: $d/SHA256SUMS missing" >&2; return 1; }
  (cd "$d" && /usr/bin/shasum -a 256 --strict -c SHA256SUMS > /dev/null) || {
    echo "install.sh: checksum verification FAILED in $d:" >&2
    (cd "$d" && /usr/bin/shasum -a 256 -c SHA256SUMS 2>&1 | /usr/bin/grep -v ': OK$' | /usr/bin/head -20) >&2
    return 1; }
  listed=$(/usr/bin/sed 's/^[0-9a-f]*  //' "$d/SHA256SUMS" | LC_ALL=C /usr/bin/sort)
  present=$(cd "$d" && /usr/bin/find . -type f ! -name SHA256SUMS | /usr/bin/sed 's|^\./||' | LC_ALL=C /usr/bin/sort)
  if [ "$listed" != "$present" ]; then
    echo "install.sh: files in $d do not match SHA256SUMS:" >&2
    /usr/bin/diff <(echo "$listed") <(echo "$present") | /usr/bin/head -20 >&2
    return 1
  fi
}

verify "$PKG" || exit 3
[ -x "$PKG/llvm/bin/llc" ] && "$PKG/llvm/bin/llc" --version > /dev/null 2>&1 || {
  echo "install.sh: the bundled code generator does not run on this Mac ($(uname -m), macOS $(sw_vers -productVersion))" >&2; exit 4; }

parent=$(dirname "$PREFIX")
/bin/mkdir -p "$parent" || exit 5
new="$PREFIX.new.$$"; old="$PREFIX.old.$$"
/bin/rm -rf "$new"
/usr/bin/ditto --noextattr --noqtn "$PKG" "$new" || { /bin/rm -rf "$new"; exit 5; }
/bin/rm -f "$new/install.sh.log"
if [ "$(id -u)" = 0 ]; then
  /usr/sbin/chown -R root:wheel "$new" || { /bin/rm -rf "$new"; exit 5; }
fi
/bin/chmod -R go-w,a+rX "$new" || { /bin/rm -rf "$new"; exit 5; }
verify "$new" || { /bin/rm -rf "$new"; exit 3; }
if [ -e "$PREFIX" ]; then /bin/mv "$PREFIX" "$old" || { /bin/rm -rf "$new"; exit 5; }; fi
if ! /bin/mv "$new" "$PREFIX"; then
  [ -e "$old" ] && /bin/mv "$old" "$PREFIX"
  /bin/rm -rf "$new"; exit 5
fi
/bin/rm -rf "$old"
verify "$PREFIX" || exit 3
echo "installed NullMoth ARM $(cat "$PREFIX/VERSION") to $PREFIX"
"$PREFIX/bin/nm-arm" check || true
