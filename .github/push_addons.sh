#!/bin/bash
# Replace the last build commit with the new add-ons. GitHub rejects pushes
# over 2 GB, so each changed folder is first uploaded on a temporary branch,
# which leaves only a small push to move the build branch.
set -euo pipefail

message=$1
branch=$(git rev-parse --abbrev-ref HEAD)
upload=build-upload

git config user.name "GitHub Actions Bot"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"

push_with_retry() {
  local label="$1"
  local max_attempts=4
  local attempt=1
  local delay=5
  local status
  shift

  while true; do
    echo "::group::${label} (attempt ${attempt}/${max_attempts})"
    if "$@"; then
      echo "::endgroup::"
      return 0
    else
      status=$?
    fi
    echo "::endgroup::"

    if (( attempt >= max_attempts )); then
      echo "::error::${label} failed after ${attempt} attempts"
      return "$status"
    fi

    echo "::warning::${label} failed; retrying in ${delay}s"
    sleep "$delay"
    attempt=$((attempt + 1))
    delay=$((delay * 2))
  done
}

git add -A
if git diff --cached --quiet; then
  echo "No changes to commit"
  exit 0
fi

mapfile -t dirs < <(git diff --cached --name-only | sed -n 's|/.*||p' | sort -u)
git reset -q

base=$(git rev-parse HEAD)
total=${#dirs[@]}

for ((i = 0; i < total; i++)); do
  dir=${dirs[$i]}
  chunk=$((i + 1))

  echo "Preparing chunk ${chunk}/${total}: ${dir}"
  git add -A -- "$dir"
  git commit -q -m "$message ($dir)"

  push_with_retry \
    "Upload chunk ${chunk}/${total} (${dir})" \
    git push -f origin "HEAD:refs/heads/$upload"
done

git add -A
git reset -q --soft "$base"
git commit -q --amend -m "$message" --author="$GITHUB_ACTOR <$GITHUB_ACTOR@users.noreply.github.com>"

push_with_retry \
  "Update branch ${branch}" \
  git push -f origin "HEAD:$branch"

if (( total > 0 )); then
  push_with_retry \
    "Delete temporary branch ${upload}" \
    git push origin --delete "$upload"
fi
