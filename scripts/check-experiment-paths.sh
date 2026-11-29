#!/usr/bin/env bash
# Checks that an experiment's changes stay in its own folders, so that editing an experiment
# cannot quietly change the default window. It fails when a changed file is outside them.
#
#   scripts/check-experiment-paths.sh pullRequestWindow
#   scripts/check-experiment-paths.sh pullRequestWindow --base main
#
# The key is the experiment's `Experiment` case key. With the key upper-cased at its first
# letter as <Name>, a change may touch only:
#   Sources/github-pr-explorer/Experiments/<Name>/
#   Sources/GitHubPRExplorerCore/Experiments/<Name>/
#   Tests/GitHubPRExplorerCoreTests/Experiments/<Name>/
#   planning/experiments/<key>.md, the experiment's record
#   the paths listed in the record's `## Seams` section, in its one fenced code block, one
#   per line. Blank lines and lines starting with `#` are ignored. A line ending in `/`
#   allows everything under that folder.
#
# The files checked are those that differ between the merge base of the base and HEAD, plus
# uncommitted and untracked changes in the working tree.
#
# Options:
#   --base <ref>   the ref to compare with, origin/main by default
set -euo pipefail
cd "$(dirname "$0")/.."

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; }

KEY=""
BASE="origin/main"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base) [[ $# -ge 2 ]] || { echo "--base needs a ref" >&2; exit 2; }; BASE="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    --*) echo "unknown option $1" >&2; exit 2 ;;
    *) [[ -z "$KEY" ]] || { echo "only one experiment key, got '$KEY' and '$1'" >&2; exit 2; }
       KEY="$1"; shift ;;
  esac
done

if [[ -z "$KEY" ]]; then
  echo "usage: scripts/check-experiment-paths.sh <experiment key> [--base <ref>]" >&2
  exit 2
fi
if [[ ! "$KEY" =~ ^[a-z][A-Za-z0-9]*$ ]]; then
  echo "'$KEY' is not an experiment key. A key is a Swift case name, such as pullRequestWindow." >&2
  exit 2
fi
NAME="$(printf '%s' "${KEY:0:1}" | tr '[:lower:]' '[:upper:]')${KEY:1}"
RECORD="planning/experiments/$KEY.md"

if [[ ! -f "$RECORD" ]]; then
  echo "No record for the experiment '$KEY'. Write $RECORD, with a '## Seams' section." >&2
  exit 1
fi

# The lines of the first fenced code block under the `## Seams` heading, before the next
# `## ` heading. Prints nothing, and exits 3, when there is no such block.
seams_block() {
  awk '
    { sub(/\r$/, "") }
    /^## / { if (in_seams && !done) exit; in_seams = ($0 == "## Seams"); next }
    !in_seams || done { next }
    /^[ \t]*(```|~~~)/ { if (in_block) { done = 1; found = 1 } else { in_block = 1 }; next }
    in_block { print }
    END { if (!found) exit 3 }
  ' "$RECORD"
}

if ! grep -qx '## Seams' <(sed 's/\r$//' "$RECORD"); then
  echo "$RECORD has no '## Seams' section. Add one with a fenced code block, empty if the experiment has no seams." >&2
  exit 1
fi
if ! SEAMS_TEXT="$(seams_block)"; then
  echo "The '## Seams' section of $RECORD has no complete fenced code block. List the seams in one, or leave it empty." >&2
  exit 1
fi

ALLOWED=(
  "Sources/github-pr-explorer/Experiments/$NAME/"
  "Sources/GitHubPRExplorerCore/Experiments/$NAME/"
  "Tests/GitHubPRExplorerCoreTests/Experiments/$NAME/"
  "$RECORD"
)
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  line="${line#./}"
  [[ -z "$line" || "$line" == \#* ]] && continue
  ALLOWED+=("$line")
done <<< "$SEAMS_TEXT"

if ! git rev-parse --verify --quiet "$BASE^{commit}" > /dev/null; then
  echo "The base '$BASE' is not a commit here. Fetch it, or pass another with --base." >&2
  exit 1
fi
MERGE_BASE="$(git merge-base "$BASE" HEAD)" || {
  echo "'$BASE' and HEAD share no history." >&2
  exit 1
}

# Every changed path, once: committed since the merge base, uncommitted, and untracked.
# Renames are listed as a deletion and an addition, so both paths are checked.
CHANGED=()
while IFS= read -r -d '' path; do
  CHANGED+=("$path")
done < <(
  {
    git diff -z --name-only --no-renames "$MERGE_BASE" HEAD
    git diff -z --name-only --no-renames HEAD
    git ls-files -z --others --exclude-standard
  } | sort -zu
)

is_allowed() {
  local path="$1" entry
  for entry in "${ALLOWED[@]}"; do
    if [[ "$entry" == */ ]]; then
      [[ "$path" == "$entry"* ]] && return 0
    else
      [[ "$path" == "$entry" ]] && return 0
    fi
  done
  return 1
}

OUTSIDE=()
for path in ${CHANGED[@]+"${CHANGED[@]}"}; do
  is_allowed "$path" || OUTSIDE+=("$path")
done

if [[ ${#OUTSIDE[@]} -gt 0 ]]; then
  echo "The experiment '$KEY' changes ${#OUTSIDE[@]} file(s) outside its folders and seams:" >&2
  for path in "${OUTSIDE[@]}"; do
    echo "  $path" >&2
  done
  echo "Move the change into an Experiments/$NAME/ folder, or, if the file is a real seam, add it to '## Seams' in $RECORD." >&2
  exit 1
fi

echo "The experiment '$KEY' stays in its folders and seams: ${#CHANGED[@]} changed file(s) checked against $BASE."
