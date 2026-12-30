#!/usr/bin/env bash
# Make the next version's package: check the content's commit, choose the number, and let
# Comeni Code's validator read it and write the file. It publishes nothing, and its token cannot.
# Settings, from the workflow: CONTENT (the content's repository), COMMIT (which commit of its
# main; empty is the newest), FOLDER (where the content is in it) and GH_TOKEN, to read releases.
set -euo pipefail
# shellcheck source=validator.env
source validator.env

FOLDER=${FOLDER:-.}
COMMIT=${COMMIT:-}
refuse() { echo "::error::$1"; exit 1; }

[[ -z $COMMIT || $COMMIT =~ ^[0-9a-f]{40}$ ]] || refuse "Give the commit in full: 40 characters."

work=$(mktemp -d)
git clone --quiet "https://github.com/$CONTENT" "$work/content"
content() { git -C "$work/content" "$@"; }
commit=$(content rev-parse --verify --quiet "${COMMIT:-origin/main}^{commit}") \
  || refuse "$COMMIT is not a commit of $CONTENT."
content merge-base --is-ancestor "$commit" origin/main || refuse "$commit is not on $CONTENT's main."
content checkout --quiet --detach "$commit"

releases=$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases" \
  --jq '.[] | select(.draft | not) | [.tag_name, ((.body // "") | split("\n")[0] // "")] | @tsv')
# Tags too: a deleted release leaves its tag, and its number can never be used again.
tags=$(gh api --paginate "repos/$GITHUB_REPOSITORY/tags" --jq '.[].name')
last=0
while read -r tag; do
  [[ $tag =~ ^v([1-9][0-9]{0,8})$ ]] || continue
  if (( BASH_REMATCH[1] > last )); then last=${BASH_REMATCH[1]}; fi
done < <(cut -f1 <<< "$releases"; echo "$tags")
while IFS=$'\t' read -r tag body; do
  [[ $body != "Content commit: $commit"* ]] || refuse "$commit is already published, as $tag."
done <<< "$releases"
version=$(( last + 1 ))

# The validator at its commit, with the exact dependencies that commit locks.
git clone --quiet "https://github.com/comeni-project/Comeni-Code" "$work/code"
git -C "$work/code" checkout --quiet --detach "$VALIDATOR"
env -u GH_TOKEN uv run --quiet --directory "$work/code" --locked --no-dev --package code-schema \
  code-schema package "$work/content/$FOLDER" --version "$version" --commit "$commit" \
  --output "$PWD/comeni-code-content.tar.gz" \
  || refuse "The content was refused, so nothing is published. If it is newer than the validator, move VALIDATOR."

printf 'version=%s\ncommit=%s\n' "$version" "$commit" >> "${GITHUB_OUTPUT:-/dev/stdout}"
