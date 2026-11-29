#!/usr/bin/env bash
# Tests scripts/check-experiment-paths.sh. Each case builds a throwaway git repo in a temp
# folder, copies the script into it, makes a change, and checks whether the script passes or
# fails, and what it names. It needs no network and leaves nothing behind.
#
#   scripts/tests/check-experiment-paths-test.sh
#
# It prints PASS or FAIL for each case, and exits non-zero if any case fails.
set -euo pipefail
cd "$(dirname "$0")/../.."

SCRIPT="$PWD/scripts/check-experiment-paths.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Keep the user's git configuration (signing, hooks, templates) out of the throwaway repos.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME="Ada Park" GIT_AUTHOR_EMAIL="ada@example.com"
export GIT_COMMITTER_NAME="Ada Park" GIT_COMMITTER_EMAIL="ada@example.com"

FAILURES=0

# A repo on a branch `experiment` off `main`, with `origin/main` pointing at main. Its record
# for pullRequestWindow allows one file seam and one folder seam, unless $1 is "no-record",
# "no-seams" or "no-block". Prints the repo's path.
new_repo() {
  local kind="${1:-}"
  local repo
  repo="$(mktemp -d "$WORK/repo.XXXXXX")"
  mkdir -p "$repo/scripts" "$repo/planning/experiments" \
    "$repo/Sources/GitHubPRExplorerCore/Configuration" "$repo/Sources/github-pr-explorer/Views" \
    "$repo/Resources/ExperimentArt"
  cp "$SCRIPT" "$repo/scripts/"
  echo "enum Experiment {}" > "$repo/Sources/GitHubPRExplorerCore/Configuration/ConfigurationSettings.swift"
  echo "struct MainWindow {}" > "$repo/Sources/github-pr-explorer/Views/MainWindow.swift"
  echo "placeholder" > "$repo/Resources/ExperimentArt/.keep"
  echo "# github-pr-explorer" > "$repo/README.md"
  case "$kind" in
    no-record) ;;
    no-seams)
      printf '# Pull request window\n\nNo seams section here.\n' \
        > "$repo/planning/experiments/pullRequestWindow.md" ;;
    no-block)
      printf '# Pull request window\n\n## Seams\n\nNone yet.\n' \
        > "$repo/planning/experiments/pullRequestWindow.md" ;;
    *)
      cat > "$repo/planning/experiments/pullRequestWindow.md" <<'EOF'
# Pull request window

## Seams

```
# The switch itself.
Sources/GitHubPRExplorerCore/Configuration/ConfigurationSettings.swift

Resources/ExperimentArt/
```

## Notes

```
Sources/github-pr-explorer/Views/MainWindow.swift
```
EOF
      ;;
  esac
  (
    cd "$repo"
    git init -q -b main
    git add -A
    git commit -q -m "Base"
    git update-ref refs/remotes/origin/main main
    git checkout -q -b experiment
  )
  echo "$repo"
}

commit_all() { (cd "$1" && git add -A && git commit -q -m "Change"); }

# expect <name> <pass|fail> <repo> <text the output must contain, or ""> [script options]
expect() {
  local name="$1" want="$2" repo="$3" needle="${4:-}"
  shift 4
  local output status
  set +e
  output="$(cd "$repo" && scripts/check-experiment-paths.sh pullRequestWindow "$@" 2>&1)"
  status=$?
  set -e
  local ok=1
  if [[ "$want" == pass && $status -ne 0 ]]; then ok=0; fi
  if [[ "$want" == fail && $status -eq 0 ]]; then ok=0; fi
  if [[ -n "$needle" && "$output" != *"$needle"* ]]; then ok=0; fi
  if [[ $ok -eq 1 ]]; then
    echo "PASS  $name"
  else
    echo "FAIL  $name (wanted $want, exit $status)"
    echo "$output" | sed 's/^/      /'
    FAILURES=$((FAILURES + 1))
  fi
}

repo="$(new_repo)"
mkdir -p "$repo/Sources/github-pr-explorer/Experiments/PullRequestWindow" \
  "$repo/Sources/GitHubPRExplorerCore/Experiments/PullRequestWindow" \
  "$repo/Tests/GitHubPRExplorerCoreTests/Experiments/PullRequestWindow"
echo "struct A {}" > "$repo/Sources/github-pr-explorer/Experiments/PullRequestWindow/A.swift"
echo "struct B {}" > "$repo/Sources/GitHubPRExplorerCore/Experiments/PullRequestWindow/B.swift"
echo "struct C {}" > "$repo/Tests/GitHubPRExplorerCoreTests/Experiments/PullRequestWindow/C.swift"
commit_all "$repo"
echo "more" >> "$repo/planning/experiments/pullRequestWindow.md"
expect "a change only inside the experiment's folders and record passes" pass "$repo" "4 changed file(s) checked"

repo="$(new_repo)"
echo "struct MainWindow { var lifted = true }" > "$repo/Sources/github-pr-explorer/Views/MainWindow.swift"
commit_all "$repo"
expect "a committed change to an unrelated file fails and names it" fail "$repo" \
  "  Sources/github-pr-explorer/Views/MainWindow.swift"

repo="$(new_repo)"
echo "struct MainWindow { var lifted = true }" > "$repo/Sources/github-pr-explorer/Views/MainWindow.swift"
expect "an uncommitted change to an unrelated file fails and names it" fail "$repo" \
  "  Sources/github-pr-explorer/Views/MainWindow.swift"

repo="$(new_repo)"
echo "enum Experiment { case pullRequestWindow }" > "$repo/Sources/GitHubPRExplorerCore/Configuration/ConfigurationSettings.swift"
commit_all "$repo"
expect "a change to a file listed in Seams passes" pass "$repo" "1 changed file(s) checked"

repo="$(new_repo)"
mkdir -p "$repo/Resources/ExperimentArt/deep"
echo "art" > "$repo/Resources/ExperimentArt/deep/one.svg"
commit_all "$repo"
expect "a change under a folder seam passes" pass "$repo" "1 changed file(s) checked"

repo="$(new_repo)"
mkdir -p "$repo/Resources/ExperimentArtwork"
echo "art" > "$repo/Resources/ExperimentArtwork/one.svg"
commit_all "$repo"
expect "a folder seam does not allow a sibling sharing its prefix" fail "$repo" \
  "  Resources/ExperimentArtwork/one.svg"

repo="$(new_repo)"
mkdir -p "$repo/Sources/github-pr-explorer/Experiments/PullRequestWindowOld"
echo "struct D {}" > "$repo/Sources/github-pr-explorer/Experiments/PullRequestWindowOld/D.swift"
commit_all "$repo"
expect "another experiment's folder fails" fail "$repo" \
  "  Sources/github-pr-explorer/Experiments/PullRequestWindowOld/D.swift"

repo="$(new_repo)"
echo "stray" > "$repo/stray.txt"
expect "an untracked stray file fails and names it" fail "$repo" "  stray.txt"

repo="$(new_repo)"
(cd "$repo" && git mv README.md docs.md && git commit -q -m "Rename")
expect "a rename of an unrelated file fails and names the old path" fail "$repo" "  README.md"
expect "  ...and the new path" fail "$repo" "  docs.md"

repo="$(new_repo)"
echo "x" >> "$repo/Sources/github-pr-explorer/Views/MainWindow.swift"
expect "a path in a code block under a later heading is not a seam" fail "$repo" "MainWindow.swift"

repo="$(new_repo no-record)"
expect "a missing record fails" fail "$repo" "No record for the experiment 'pullRequestWindow'"

repo="$(new_repo no-seams)"
expect "a record without a Seams section fails" fail "$repo" "has no '## Seams' section"

repo="$(new_repo no-block)"
expect "a Seams section without a code block fails" fail "$repo" "has no complete fenced code block"

repo="$(new_repo)"
echo "struct MainWindow { var lifted = true }" > "$repo/Sources/github-pr-explorer/Views/MainWindow.swift"
commit_all "$repo"
(cd "$repo" && git branch -q tip HEAD)
expect "against origin/main by default, a committed stray change fails" fail "$repo" "MainWindow.swift"
expect "  ...and with --base at the branch's own tip it passes" pass "$repo" "0 changed file(s) checked against tip" --base tip
expect "a base that does not exist fails clearly" fail "$repo" "is not a commit here" --base nowhere

echo
if [[ $FAILURES -gt 0 ]]; then
  echo "$FAILURES case(s) failed."
  exit 1
fi
echo "All cases passed."
