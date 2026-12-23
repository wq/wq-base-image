#!/bin/bash
# Push the locally built images, then create (or update) the GitHub release.
#
# Inputs (environment): MODE, VERSION, PREVIOUS, IS_LATEST and TAGS (from
#   plan.sh, e.g. "3.2.1,3.2,v3,3,latest"), GH_TOKEN, GITHUB_SHA,
#   GITHUB_REPOSITORY
# Expects notes.md (from release-notes.sh) in the current directory.

set -euo pipefail

V="${VERSION#v}"
IMAGES=(base ssh dev)

# 1. Push the exact version (3.2.1) of all three images first, then the
#    moving tags (3.2, v3, 3, latest), so a failed push never leaves a
#    moving tag pointing at an incomplete release.

ORDERED=("$V")
IFS=, read -r -a ALL_TAGS <<< "$TAGS"
for TAG in "${ALL_TAGS[@]}"; do
    [ "$TAG" = "$V" ] || ORDERED+=("$TAG")
done

for TAG in "${ORDERED[@]}"; do
    for IMAGE in "${IMAGES[@]}"; do
        echo "Pushing ghcr.io/wq/$IMAGE:$TAG"
        docker push -q "ghcr.io/wq/$IMAGE:$TAG"
    done
done

# 2. Release

if [ "$MODE" = auto ]; then
    # Patch release: tag the current main commit, whose image files match
    # $PREVIOUS (plan.sh checked)
    gh release create "$VERSION" --target "$GITHUB_SHA" \
        --title "$V" --notes-file notes.md --latest

elif gh release view "$VERSION" > /dev/null 2>&1; then
    # Release created by hand (gh release create v3.2.0): keep its notes,
    # and add or replace the generated part below them
    gh release view "$VERSION" --json body -q .body |
        awk '/<!-- list_versions -->/ { exit } { print }' > body.md
    cat notes.md >> body.md
    gh release edit "$VERSION" --notes-file body.md

else
    # Tag pushed by hand (git push origin v3.2.0): GitHub's list of changes
    # since the previous release, then the generated part
    {
        if [ -n "$PREVIOUS" ]; then
            gh api "repos/$GITHUB_REPOSITORY/releases/generate-notes" \
                -f tag_name="$VERSION" -f previous_tag_name="$PREVIOUS" --jq .body
            echo ""
        fi
        cat notes.md
    } > body.md
    gh release create "$VERSION" --verify-tag \
        --title "$V" --notes-file body.md --latest="$IS_LATEST"
fi
