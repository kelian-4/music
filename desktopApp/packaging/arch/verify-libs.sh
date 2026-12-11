#!/usr/bin/env bash
set -euo pipefail

root=${1:-/opt/amber}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

runtime="$root/lib/runtime/lib"
libs="$work/libs"
shim="$work/shim"
mkdir -p "$libs" "$shim"

is_x86_64() {
  local header
  header=$(readelf -h "$1" 2>/dev/null) || return 1
  [[ $header == *'Advanced Micro Devices X86-64'* ]]
}

while IFS= read -r jar; do
  dir="$libs/$(basename "$jar" .jar)"
  mkdir -p "$dir"
  unzip -o -q "$jar" '*.so' '*.so.*' -d "$dir" 2>/dev/null || true
done < <(find "$root" -name '*.jar')

find "$libs" -type d \( -iname '*musl*' -o -iname '*android*' -o -iname '*bsd*' -o -iname '*sunos*' \) -prune -exec rm -rf {} +

mapfile -t candidates < <(
  find "$libs" "$runtime" -type f \( -name '*.so' -o -name '*.so.*' \)
  find "$root/bin" "$root/lib" -maxdepth 1 -type f
)

for f in "${candidates[@]}"; do
  is_x86_64 "$f" || continue
  soname=$(readelf -d "$f" 2>/dev/null | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p')
  soname=$(basename "${soname:-}")
  if [ -n "$soname" ] && [ ! -e "$shim/$soname" ]; then
    ln -s "$f" "$shim/$soname"
  fi
done

dirs=$(printf '%s\n' "${candidates[@]}" | xargs -n1 dirname | sort -u | paste -sd: -)
ld_path="$shim:$runtime:$runtime/server:$dirs"

status=0
for f in "${candidates[@]}"; do
  is_x86_64 "$f" || continue
  case "$(basename "$f")" in
    libavplugin-*) continue ;;
  esac
  missing=$(LD_LIBRARY_PATH="$ld_path" ldd "$f" 2>&1 | grep 'not found' || true)
  if [ -n "$missing" ]; then
    shown=${f#"$work"/libs/}
    shown=${shown#"$root"/}
    echo "$shown"
    echo "$missing"
    status=1
  fi
done

if [ "$status" -eq 0 ]; then
  echo "no missing system library"
fi
exit "$status"
