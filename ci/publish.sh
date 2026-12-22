#!/bin/bash
# Replaces branch $2 with the contents of folder $1 (big files are split; join them with cat).
set -euo pipefail
cd "$1"
find . -type f -size +45M -exec split -b 45m {} {}.part- \; -exec rm {} \;
git init -q -b "$2"
git config user.name github-actions
git config user.email github-actions@users.noreply.github.com
git add -A
git commit -qm "Results for ${GITHUB_SHA::7}"
git push -fq "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" "$2"
