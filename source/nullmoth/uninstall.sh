#!/bin/bash
# uninstall.sh [--prefix DIR] [--user NAME]... : remove NullMoth ARM.
#
# Removes the installed package (default /Library/NullMoth/arm). For each --user given, also removes the
# translated apps listed in that user's manifest (~/Library/Application Support/NullMoth/arm/translated.json),
# and then that manifest. Only a listed .app inside that user's ~/Applications/NullMoth ARM is ever deleted;
# originals, logs and anything not in the manifest are left alone.
set -u
PREFIX=/Library/NullMoth/arm
USERS=()
while [ $# -gt 0 ]; do
  case $1 in
    --prefix) PREFIX=${2:?--prefix needs a directory}; shift 2 ;;
    --user) USERS+=("${2:?--user needs a name}"); shift 2 ;;
    -h|--help) /usr/bin/sed -n '2,7p' "$0"; exit 0 ;;
    *) echo "uninstall.sh: unknown argument $1" >&2; exit 2 ;;
  esac
done
PREFIX=${PREFIX%/}
case $PREFIX in
  ""|/|/Library|/Library/NullMoth|/usr|/usr/local|/Applications|/Users|/System|/System/*|/bin|/sbin)
    echo "uninstall.sh: refusing prefix $PREFIX" >&2; exit 2 ;;
esac
# Only a directory that is an nm-arm install is removed.
if [ -e "$PREFIX" ] && ! { [ -f "$PREFIX/VERSION" ] && [ -x "$PREFIX/bin/nm-arm" ]; }; then
  echo "uninstall.sh: $PREFIX does not look like a NullMoth ARM install; not removing it" >&2; exit 2
fi

rc=0
for u in ${USERS[@]+"${USERS[@]}"}; do
  home=$(/usr/bin/dscl . -read "/Users/$u" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}')
  if [ -z "$home" ] || [ ! -d "$home" ]; then echo "uninstall.sh: no home folder for user $u" >&2; rc=1; continue; fi
  man="$home/Library/Application Support/NullMoth/arm/translated.json"
  outroot="$home/Applications/NullMoth ARM"
  [ -f "$man" ] || { echo "$u: no translated apps"; continue; }
  i=0; failed=0
  while out=$(/usr/bin/plutil -extract "apps.$i.output" raw -o - "$man" 2>/dev/null); do
    cont=$(/usr/bin/plutil -extract "apps.$i.container" raw -o - "$man" 2>/dev/null) || cont=""
    i=$((i + 1))
    if [ -n "$cont" ]; then
      # an app that must sit beside its data: <outroot>/<container>/<App>.app plus links nm-arm made
      crest=${cont#"$outroot"/}
      case $cont in "$outroot"/*) ;; *) echo "$u: skipping $cont (outside $outroot)" >&2; failed=1; continue ;; esac
      case $crest in */*|.*|"") echo "$u: skipping $cont (not directly inside $outroot)" >&2; failed=1; continue ;; esac
      [ "$(dirname "$out")" = "$cont" ] && case $out in *.app) true ;; *) false ;; esac \
        || { echo "$u: skipping $out (not an app directly inside $cont)" >&2; failed=1; continue; }
      if [ -d "$cont" ] && [ ! -L "$cont" ]; then
        /usr/bin/find "$cont" -mindepth 1 -maxdepth 1 -type l -exec /bin/rm -f {} \;
        [ -d "$out" ] && [ ! -L "$out" ] && /bin/rm -rf "$out"
        /bin/rmdir "$cont" 2>/dev/null && echo "$u: removed $cont" || echo "$u: removed $out; $cont kept (holds other files)"
      fi
      continue
    fi
    case $out in
      "$outroot"/*.app)
        rest=${out#"$outroot"/}
        case $rest in */*|.*) echo "$u: skipping $out (not directly inside $outroot)" >&2; failed=1; continue ;; esac
        if [ -L "$out" ]; then echo "$u: skipping $out (a symlink)" >&2; failed=1; continue; fi
        if [ -d "$out" ]; then /bin/rm -rf "$out" && echo "$u: removed $out" || failed=1; fi ;;
      *) echo "$u: skipping $out (outside $outroot)" >&2; failed=1 ;;
    esac
  done
  if [ $failed = 0 ]; then
    /bin/rm -f "$man" "$(dirname "$man")/.lock"
    /bin/rmdir "$outroot" 2>/dev/null || true
  else
    rc=1
  fi
done

if [ -e "$PREFIX" ]; then
  /bin/rm -rf "$PREFIX" && echo "removed $PREFIX" || rc=1
fi
exit $rc
