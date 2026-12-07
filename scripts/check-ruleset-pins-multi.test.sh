#!/usr/bin/env bash
# MAL-961 acceptance: either ruleset drifting from the shared list must fail.
# Only local, throwaway git history and saved API-shaped JSON are used.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_COMMITTER_NAME=t
export GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_EMAIL=t@example.com
unset GITHUB_STEP_SUMMARY

git init -q -b master "$work/repo"
cd "$work/repo"
mkdir -p .github/workflows
printf 'first\n' > .github/workflows/first.yml
printf 'second\n' > .github/workflows/second.yml
git add .
git commit -q -m 'ci: fixture workflows'
sha=$(git rev-parse HEAD)

python3 - "$work" "$sha" <<'PY'
import json
from pathlib import Path
import sys

work, sha = Path(sys.argv[1]), sys.argv[2]
pins = {f".github/workflows/{name}.yml": sha for name in ("first", "second")}
(work / "pins.txt").write_text("".join(f"{path} {pin}\n" for path, pin in pins.items()))
for name, ruleset_id in (("required", 24585672), ("staging", 999001)):
    for drift in (False, True):
        workflows = [
            {"repository_id": 1407359561, "path": path, "sha": pin}
            for path, pin in pins.items()
        ]
        if drift:
            workflows[0]["sha"] = "0" * 40
        payload = {
            "id": ruleset_id,
            "name": f"org-checks-{name}",
            "target": "branch",
            "enforcement": "active",
            "rules": [{"type": "workflows", "parameters": {"workflows": workflows}}],
        }
        suffix = "drift" if drift else "match"
        (work / f"{name}-{suffix}.json").write_text(json.dumps(payload))
PY

passed=0 failed=0
check() { # NAME EXPECTED_RC REQUIRED_FIXTURE STAGING_FIXTURE [DRIFT_ID]
  local name=$1 expected=$2 required=$3 staging=$4 drift_id=${5:-} rc=0 output
  output=$("$here/scripts/check-ruleset-pins.sh" --manifest "$work/pins.txt" \
    --ruleset "$work/required-$required.json" --ruleset "$work/staging-$staging.json" 2>&1) || rc=$?
  if [ "$rc" = "$expected" ] && {
    [ -z "$drift_id" ] || grep -q "^::error title=ruleset-pins::.*($drift_id)" <<< "$output"
  }; then
    echo "ok: $name"
    passed=$((passed + 1))
  else
    echo "not ok: $name (wanted $expected, got $rc)"
    printf '%s\n' "$output"
    failed=$((failed + 1))
  fi
}

check 'both rulesets match' 0 match match
check 'primary drift fails even when staging matches' 1 drift match 24585672
check 'staging drift fails even when primary matches' 1 match drift 999001
printf 'multi-ruleset acceptance: %s passed, %s failed (1 matching pair, 2 drift refusals expected)\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
