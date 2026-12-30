#!/usr/bin/env bash
# Publish comeni-code-content.tar.gz, which package.sh made, as version VERSION of COMMIT of the
# repository CONTENT. It runs nothing but this script and `gh`, for its token can publish.
set -euo pipefail

FILE=comeni-code-content.tar.gz
refuse() { echo "::error::$1"; exit 1; }
[[ $VERSION =~ ^[1-9][0-9]*$ && $COMMIT =~ ^[0-9a-f]{40}$ && -s $FILE ]] \
  || refuse "There is no package to publish."

# A run that was stopped may have left a draft; nobody ever saw it.
drafts=$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases" --jq '.[] | select(.draft) | .id')
for id in $drafts; do gh api --method DELETE "repos/$GITHUB_REPOSITORY/releases/$id"; done

gh release create "v$VERSION" "$FILE" --repo "$GITHUB_REPOSITORY" --draft --target main \
  --title "Content $VERSION" --notes "Content commit: $COMMIT

https://github.com/$CONTENT/commit/$COMMIT"
gh release edit "v$VERSION" --repo "$GITHUB_REPOSITORY" --draft=false --latest
[[ $(gh api "repos/$GITHUB_REPOSITORY/releases/tags/v$VERSION" --jq .immutable) == true ]] \
  || refuse "v$VERSION is published but can still be changed: turn immutable releases on."
echo "Published content $VERSION, from $COMMIT." | tee -a "$GITHUB_STEP_SUMMARY"
