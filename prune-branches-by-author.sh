#!/usr/bin/env bash
#
# prune-branches-by-author.sh
# Find remote branches whose tip commit was authored by one of the named
# authors and optionally delete them from the remote.
#
# Usage:
#   ./prune-branches-by-author.sh              # dry run: just list them
#   ./prune-branches-by-author.sh --delete     # delete (asks to confirm)
#   ./prune-branches-by-author.sh --delete -y  # delete without prompting
#   REMOTE=upstream ./prune-branches-by-author.sh   # target a different remote

set -euo pipefail

REMOTE="${REMOTE:-origin}"
DO_DELETE=false
ASSUME_YES=false

# Authors whose branches should be pruned.
AUTHORS=("Jody Patroni" "Chris Graham")

for arg in "$@"; do
  case "$arg" in
    --delete) DO_DELETE=true ;;
    -y|--yes) ASSUME_YES=true ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

# Must be inside a git repo
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
  echo "Error: not inside a git repository." >&2; exit 1
}

echo "Fetching and pruning '$REMOTE'..."
git fetch --prune "$REMOTE"

# Resolve the remote's default branch (e.g. main / master) so we never delete it
if ! git symbolic-ref --quiet "refs/remotes/$REMOTE/HEAD" >/dev/null 2>&1; then
  git remote set-head "$REMOTE" --auto >/dev/null 2>&1 || true
fi
default="$(git symbolic-ref --quiet "refs/remotes/$REMOTE/HEAD" 2>/dev/null \
          | sed "s@^refs/remotes/$REMOTE/@@")" || true

echo "Pruning branches on '$REMOTE' authored by: ${AUTHORS[*]}"
echo

# Collect branches whose tip commit author matches one of the names.
candidates=()
while IFS=$'\t' read -r ref author; do
  short="${ref#refs/remotes/}"                 # origin/feature/foo
  # git renders refs/remotes/origin/HEAD short name as the bare remote name.
  [ "$short" = "$REMOTE" ] && continue
  [ "$short" = "$REMOTE/HEAD" ] && continue
  [ -n "${default:-}" ] && [ "$short" = "$REMOTE/$default" ] && continue

  for name in "${AUTHORS[@]}"; do
    if [ "$author" = "$name" ]; then
      candidates+=("${short#"$REMOTE/"}")       # strip "origin/" -> bare branch name
      break
    fi
  done
done < <(git for-each-ref --format='%(refname)%09%(authorname)' "refs/remotes/$REMOTE")

if [ "${#candidates[@]}" -eq 0 ]; then
  echo "No branches on '$REMOTE' match the named authors. Nothing to do."
  exit 0
fi

echo "Branches on '$REMOTE' authored by the named authors (${#candidates[@]}):"
printf '  %s\n' "${candidates[@]}"
echo

if [ "$DO_DELETE" != true ]; then
  echo "Dry run. Re-run with --delete to remove these from '$REMOTE'."
  exit 0
fi

if [ "$ASSUME_YES" != true ]; then
  read -r -p "Delete these ${#candidates[@]} branches from '$REMOTE'? [y/N] " reply
  case "$reply" in
    [yY]|[yY][eE][sS]) ;;
    *) echo "Aborted."; exit 0 ;;
  esac
fi

# Delete in one push call
git push "$REMOTE" --delete "${candidates[@]}"
echo "Done."
