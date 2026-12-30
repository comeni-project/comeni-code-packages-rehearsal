#!/usr/bin/env bash
# Publish the content as the next version, or with --dry-run only make the package.
# Settings, from the workflow: VALIDATOR (a commit of Comeni-Code), CONTENT (the content's
# repository), COMMIT (which commit of its main; empty is the newest), FOLDER (where the content
# is in it) and GH_TOKEN. If it refuses, nothing is published and no number is used.
set -euo pipefail

FILE=comeni-code-content.tar.gz
FOLDER=${FOLDER:-.}
COMMIT=${COMMIT:-}
dry=${1:-}
refuse() { echo "::error::$1"; exit 1; }

[[ -z $COMMIT || $COMMIT =~ ^[0-9a-f]{40}$ ]] || refuse "Give the commit in full: 40 characters."

work=$(mktemp -d)
git clone --quiet "https://github.com/$CONTENT" "$work/content"
git() { command git -C "$work/content" "$@"; }
commit=$(git rev-parse --verify --quiet "${COMMIT:-origin/main}^{commit}") \
  || refuse "$COMMIT is not a commit of $CONTENT."
git merge-base --is-ancestor "$commit" origin/main || refuse "$commit is not on $CONTENT's main."
git checkout --quiet --detach "$commit"

releases=$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases" \
  --jq '.[] | [.draft, .id, .tag_name, (.body | split("\n")[0])] | @tsv')
last=0
while IFS=$'\t' read -r draft _ tag body; do
  [[ $draft == false && $tag =~ ^v([1-9][0-9]*)$ ]] || continue
  (( BASH_REMATCH[1] > last )) && last=${BASH_REMATCH[1]}
  [[ $body != "Content commit: $commit"* ]] || refuse "$commit is already published, as $tag."
done <<< "$releases"
version=$(( last + 1 ))

uvx --quiet \
  --from "git+https://github.com/comeni-project/Comeni-Code@$VALIDATOR#subdirectory=packages/code-schema" \
  code-schema package "$work/content/$FOLDER" --version "$version" --commit "$commit" --output "$work/$FILE" \
  || refuse "The content was refused, so nothing is published. If it is newer than the validator, move VALIDATOR."

[[ $dry != --dry-run ]] || { echo "A dry run: nothing is published."; exit 0; }

# A run that was stopped may have left a draft; nobody ever saw it.
while IFS=$'\t' read -r draft id _; do
  [[ $draft != true ]] || gh api --method DELETE "repos/$GITHUB_REPOSITORY/releases/$id"
done <<< "$releases"

gh release create "v$version" "$work/$FILE" --repo "$GITHUB_REPOSITORY" --draft --target main \
  --title "Content $version" --notes "Content commit: $commit

https://github.com/$CONTENT/commit/$commit"
gh release edit "v$version" --repo "$GITHUB_REPOSITORY" --draft=false --latest
[[ $(gh api "repos/$GITHUB_REPOSITORY/releases/tags/v$version" --jq .immutable) == true ]] \
  || refuse "v$version is published but can still be changed: turn immutable releases on."
echo "Published content $version, from $commit." | tee -a "$GITHUB_STEP_SUMMARY"
