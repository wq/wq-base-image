#!/bin/bash
# Decide what this workflow run should release, and write the answer to
# $GITHUB_OUTPUT.
#
# Modes:
#   tag   A vX.Y.Z tag was pushed by hand (e.g. v3.2.0): build that version.
#   auto  Scheduled or manual run: the next patch after the newest release
#         (e.g. v3.2.0 -> v3.2.1), only if something changed upstream.
#   test  Pull request: build the next patch version, publish nothing.
#
# Inputs (environment): EVENT, GITHUB_REF, GITHUB_REF_NAME, DRY_RUN, FORCE
# Outputs: mode, version, previous (the release to compare with), is_latest,
#   dry_run, build, reasons (Markdown list, auto mode only),
#   tags (e.g. "3.2.1,3.2,v3,3,latest"), base_tags, ssh_tags (full names)

set -euo pipefail

# Files that change what goes into the images.  Unreleased changes to any
# of these pause automatic releases until a new version is tagged.
IMAGE_FILES=(Dockerfile Dockerfile.ssh sshd_config .devcontainer/)

output() {
    echo "$1<<EOF" >> "$GITHUB_OUTPUT"
    echo "$2" >> "$GITHUB_OUTPUT"
    echo "EOF" >> "$GITHUB_OUTPUT"
}

# Release tags (vX.Y.Z), oldest first
semver_tags() {
    git tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V || true
}

LATEST=$(semver_tags | tail -n1)
[ "${DRY_RUN:-}" = true ] || DRY_RUN=false

# 1. Version to build, and the release to compare it with (the one before
#    it, e.g. v3.1.1 for v3.2.0)

case "$EVENT" in
    push)
        MODE=tag
        VERSION="$GITHUB_REF_NAME"
        if ! [[ "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
            echo "::error::Tag $VERSION is not of the form vX.Y.Z"
            exit 1
        fi
        if ! semver_tags | grep -qxF "$VERSION"; then
            echo "::error::Tag $VERSION not found"
            exit 1
        fi
        PREVIOUS=$(semver_tags | awk -v v="$VERSION" '$0 == v { print p; exit } { p = $0 }')
        ;;
    schedule|workflow_dispatch|pull_request)
        if [ -z "$LATEST" ]; then
            echo "::error::No vX.Y.Z release tag found"
            exit 1
        fi
        IFS=. read -r MAJOR MINOR PATCH <<< "${LATEST#v}"
        VERSION="v$MAJOR.$MINOR.$((PATCH + 1))"
        PREVIOUS="$LATEST"
        if [ "$EVENT" = pull_request ]; then
            MODE=test
            DRY_RUN=true
        else
            MODE=auto
            if [ "$GITHUB_REF" != refs/heads/main ] && ! $DRY_RUN; then
                echo "::error::Automatic releases only run on main (use dry_run on other branches)"
                exit 1
            fi
        fi
        ;;
    *)
        echo "::error::Unexpected event $EVENT"
        exit 1
        ;;
esac

# 2. Automatic releases only: stop if main has unreleased image changes,
#    and skip if nothing changed upstream

BUILD=true
REASONS=""

if [ "$MODE" = auto ]; then
    CHANGED=$(git diff --name-only "$PREVIOUS" HEAD -- "${IMAGE_FILES[@]}" | paste -sd, - | sed 's/,/, /g')
    if [ -n "$CHANGED" ]; then
        MESSAGE="Unreleased image changes on main since $PREVIOUS ($CHANGED). Tag a release to resume automatic updates."
        if $DRY_RUN; then
            echo "::warning::$MESSAGE"
        else
            echo "::error::$MESSAGE"
            exit 1
        fi
    fi

    PREV_IMAGE="ghcr.io/wq/ssh:${PREVIOUS#v}"
    UPSTREAM=$(awk 'toupper($1) == "FROM" { print $2; exit }' Dockerfile)
    docker pull -q "$UPSTREAM" > /dev/null
    docker pull -q "$PREV_IMAGE" > /dev/null

    layers() {
        docker image inspect -f '{{range .RootFS.Layers}}{{println .}}{{end}}' "$1" | grep .
    }

    # The upstream image's top layer is part of our image unless upstream
    # has been rebuilt since.
    UPSTREAM_TOP=$(layers "$UPSTREAM" | tail -n1)
    if ! layers "$PREV_IMAGE" | grep -qxF "$UPSTREAM_TOP"; then
        REASONS+="* Upstream \`$UPSTREAM\` image updated"$'\n'
    fi

    # Debian and NodeSource packages with newer versions available
    # (fails the run if apt-get update fails, rather than reporting none)
    UPGRADABLE=$(docker run --rm "$PREV_IMAGE" bash -c \
        'apt-get update -qq > /dev/null && { apt list --upgradable 2> /dev/null | grep -v "^Listing" || true; }')
    COUNT=$(grep -c . <<< "$UPGRADABLE" || true)
    if [ "$COUNT" -gt 0 ]; then
        echo "Upgradable packages in $PREVIOUS:"
        echo "$UPGRADABLE"
        REASONS+="* $COUNT Debian package(s) had updates available"$'\n'
    fi

    if [ -z "$REASONS" ] && [ "${FORCE:-}" = true ]; then
        REASONS="* Manual rebuild requested"$'\n'
    fi

    if [ -n "$REASONS" ]; then
        echo "Changes found:"
        echo "$REASONS"
    else
        BUILD=false
        echo "::notice::No upstream changes since $PREVIOUS; nothing to release."
        if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
            echo "No upstream changes since $PREVIOUS; nothing to release." >> "$GITHUB_STEP_SUMMARY"
        fi
    fi
fi

# 3. Image tags: always the exact version (3.2.1), plus each moving tag
#    (3.2, v3, 3, latest) for which this is the newest release, so moving
#    tags never go backwards (e.g. a v3.1.2 fix after v3.2.0 only gets 3.1).

# Newest release starting with a prefix, counting this one
newest() {
    { semver_tags; echo "$VERSION"; } | sort -uV | awk -v p="$1" 'index($0, p) == 1' | tail -n1
}

V="${VERSION#v}"
IFS=. read -r MAJOR MINOR _ <<< "$V"
TAGS=("$V")
[ "$(newest "v$MAJOR.$MINOR.")" = "$VERSION" ] && TAGS+=("$MAJOR.$MINOR")
[ "$(newest "v$MAJOR.")" = "$VERSION" ] && TAGS+=("v$MAJOR" "$MAJOR")
IS_LATEST=$([ "$(newest v)" = "$VERSION" ] && echo true || echo false)
$IS_LATEST && TAGS+=(latest)

echo "Mode: $MODE, version: $VERSION, previous: ${PREVIOUS:-none}, tags: ${TAGS[*]}, dry run: $DRY_RUN"

image_tags() {
    printf "ghcr.io/wq/$1:%s\n" "${TAGS[@]}"
}

{
    echo "mode=$MODE"
    echo "version=$VERSION"
    echo "previous=$PREVIOUS"
    echo "is_latest=$IS_LATEST"
    echo "dry_run=$DRY_RUN"
    echo "build=$BUILD"
    echo "tags=$(IFS=,; echo "${TAGS[*]}")"
} >> "$GITHUB_OUTPUT"
output reasons "$REASONS"
output base_tags "$(image_tags base)"
output ssh_tags "$(image_tags ssh)"
