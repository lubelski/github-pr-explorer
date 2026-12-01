#!/usr/bin/env bash
# Plays the layout workflows against the hard set, in windows that are never put on screen, and
# checks the layout after every step: no marked view runs past its column or the window, no title
# takes more than three lines, and the selected row stays in view. A failure listed in
# docs/layout-workflows/known-failures.txt is reported and allowed; any other fails the check.
# See `LayoutWorkflowRunner` and `LayoutWorkflow.all`.
#
#   scripts/check-layout-workflows.sh                         every workflow
#   scripts/check-layout-workflows.sh stack-step-through      only the workflows named
#   scripts/check-layout-workflows.sh --list                  the workflows
#   scripts/check-layout-workflows.sh --update                rewrite the known list with today's
#                                                             failures, for the workflows played
#   scripts/check-layout-workflows.sh --renders               also draw every open window after
#                                                             every step, into build/renders/workflows
#
# Exits 1 when a failure is not in the known list, 2 for a bad argument.
set -euo pipefail
cd "$(dirname "$0")/.."

KNOWN="docs/layout-workflows/known-failures.txt"
ARGS=(--known "$KNOWN")
while [[ $# -gt 0 ]]; do
  case "$1" in
    --update) ARGS+=(--write-known); shift ;;
    --renders) rm -rf build/renders/workflows; ARGS+=(--renders build/renders/workflows); shift ;;
    --list) ARGS+=(--list); shift ;;
    --*) echo "unknown option $1" >&2; exit 2 ;;
    *) ARGS+=("$1"); shift ;;
  esac
done

scripts/prepare-render-binary.sh
# A workflow quits on its own. The timeout only guards against a step that never settles.
timeout 900 build/render/pr-inspector --run-layout-workflows "${ARGS[@]}"
