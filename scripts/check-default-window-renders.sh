#!/usr/bin/env bash
# Redraws the pinned states of the default window, every experiment off and light appearance
# only, and compares each with its reference image byte for byte. It fails if any differs or
# is missing, so a change to the default window cannot slip in unnoticed. The renders come
# from `scripts/render-previews.sh`, which puts no window on screen.
#
#   scripts/check-default-window-renders.sh            compare, exit 1 when any differs
#   scripts/check-default-window-renders.sh --update   redraw and rewrite the references
#
# The pinned states are the PNG files in docs/reference-renders/default-window, one per state,
# named after it. To pin another state, add its file with --update after naming it:
#
#   touch docs/reference-renders/default-window/list-widest.png
#   scripts/check-default-window-renders.sh --update
#
# The new images go to build/reference-render-check, where each can be opened beside its
# reference.
set -euo pipefail
cd "$(dirname "$0")/.."

REFERENCES="docs/reference-renders/default-window"
OUT="build/reference-render-check"
UPDATE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --update) UPDATE=1; shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done

STATES=()
for file in "$REFERENCES"/*.png; do
  [[ -e "$file" ]] && STATES+=("$(basename "$file" .png)")
done
if [[ ${#STATES[@]} -eq 0 ]]; then
  echo "No reference images in $REFERENCES." >&2
  exit 2
fi

rm -rf "$OUT"
scripts/render-previews.sh --out "$OUT" --appearances light "${STATES[@]}" >/dev/null

DIFFERENT=()
for state in "${STATES[@]}"; do
  new="$OUT/$state-light.png"
  reference="$REFERENCES/$state.png"
  if [[ ! -s "$new" ]]; then
    echo "missing  $state: no new image was drawn" >&2
    DIFFERENT+=("$state")
  elif [[ -n "$UPDATE" ]]; then
    if cmp -s "$new" "$reference"; then
      echo "same     $state"
    else
      cp "$new" "$reference"
      echo "updated  $reference"
    fi
  elif [[ ! -s "$reference" ]]; then
    echo "missing  $state: $reference is empty; run with --update to draw it" >&2
    DIFFERENT+=("$state")
  elif cmp -s "$new" "$reference"; then
    echo "same     $state"
  else
    echo "DIFFERS  $state: compare $new with $reference" >&2
    DIFFERENT+=("$state")
  fi
done

if [[ ${#DIFFERENT[@]} -gt 0 ]]; then
  echo "${#DIFFERENT[@]} of ${#STATES[@]} states differ from their reference: ${DIFFERENT[*]}" >&2
  echo "If the change is meant, run scripts/check-default-window-renders.sh --update and commit the new references." >&2
  exit 1
fi
echo "All ${#STATES[@]} states match their reference."
