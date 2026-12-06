#!/usr/bin/env bash
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'GH'
#!/usr/bin/env bash
path=${*: -1}
case "$path" in
  repos/*/actions/runs/*/jobs*)
    cat <<'JSON'
{"jobs":[
 {"id":1,"name":"Linux","status":"completed","conclusion":"success","steps":[]},
 {"id":2,"name":"Arch","status":"completed","conclusion":"failure","steps":[
   {"name":"Build","conclusion":"success"},
   {"name":"Look for missing libraries","conclusion":"failure"}]},
 {"id":3,"name":"Report","status":"in_progress","conclusion":null,"steps":[]}
]}
JSON
    ;;
  repos/*/actions/jobs/1/logs)
    printf '2026-12-03T09:40:00.1234567Z BUILD SUCCESSFUL in 3m 12s\n'
    ;;
  repos/*/actions/jobs/2/logs)
    case " $* " in
      *" --allow-escape-sequences "*) ;;
      *)
        echo "the response contains terminal escape sequences; pass --allow-escape-sequences to output it anyway"
        exit 1
        ;;
    esac
    printf '2026-12-03T09:50:00.1234567Z line one\n2026-12-03T09:50:01.1234567Z \033[31mlibfoo.so.1 => not found\033[0m\r\n'
    ;;
  *)
    echo "unexpected gh call: $*" >&2
    exit 1
    ;;
esac
GH
chmod +x "$tmp/bin/gh"

git init --quiet --bare "$tmp/remote.git"

export PATH="$tmp/bin:$PATH"
export GITHUB_REPOSITORY=owner/repo
export GITHUB_RUN_ID=42
export GITHUB_WORKFLOW="Build desktop"
export GITHUB_REF_NAME=feat/desktop
export GITHUB_SHA=abc123
export GITHUB_EVENT_NAME=push
export STATUS_REMOTE="$tmp/remote.git"

"$here/ci-status.sh"
GITHUB_RUN_ID=43 "$here/ci-status.sh"

git clone --quiet --branch ci-status "$tmp/remote.git" "$tmp/check"
file="$tmp/check/ci-status.md"

grep -q '^- run: 43$' "$file"
grep -q '^| Linux | success |$' "$file"
grep -q '^| Arch | failure |$' "$file"
grep -q 'failed step: Look for missing libraries' "$file"
grep -q '^line one$' "$file"
grep -q 'BUILD SUCCESSFUL in 3m 12s' "$file"
grep -q '<summary>Linux (success)</summary>' "$file"
grep -q 'libfoo.so.1 => not found' "$file"
if grep -q '^| Report |' "$file"; then echo 'the report job lists itself' >&2; exit 1; fi
if grep -q $'\x1b' "$file"; then echo 'escape sequences were not stripped' >&2; exit 1; fi
if grep -q $'\r' "$file"; then echo 'carriage returns were not stripped' >&2; exit 1; fi
if grep -q 'terminal escape sequences' "$file"; then echo 'the log fetch was refused' >&2; exit 1; fi
if grep -q '09:50:0' "$file"; then echo 'log timestamps were not stripped' >&2; exit 1; fi
test "$(git -C "$tmp/check" rev-list --count HEAD)" = 2
git -C "$tmp/check" log -1 --format=%s | grep -q '\[skip ci\]'
test "$(git -C "$tmp/check" log -1 --format=%an)" = 'github-actions[bot]'

echo "ci-status: all checks passed"
