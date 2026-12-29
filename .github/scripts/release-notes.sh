#!/bin/bash
# Compare two builds of the ssh image (which contains everything in base)
# and print release notes as Markdown.
#
# Usage: release-notes.sh OLD_IMAGE OLD_LABEL NEW_IMAGE NEW_LABEL
#   OLD_IMAGE may be empty (or unavailable) for a first release.
#   Set REASONS (Markdown list) for an automatic rebuild's header.
#
# Also writes changed=true|false to $GITHUB_OUTPUT (if set): whether any
# software or package version differs from OLD_IMAGE.

set -euo pipefail
export LC_ALL=C

OLD_IMAGE=$1
OLD_LABEL=$2
NEW_IMAGE=$3
NEW_LABEL=$4

LIST_VERSIONS="$(dirname "$0")/../../list_versions.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Table rows from list_versions.sh: "Software | Version | Notes"
version_rows() {
    docker run -i --rm "$1" bash < "$LIST_VERSIONS" |
        awk -F' [|] ' 'NF == 3 && $1 != "Software" && $1 != "---"'
}

# "package version" for every installed Debian package
package_list() {
    docker run --rm "$1" dpkg-query -W -f='${db:Status-Status} ${Package} ${Version}\n' |
        awk '$1 == "installed" { print $2, $3 }' | sort
}

version_rows "$NEW_IMAGE" > "$TMP/new_versions"
package_list "$NEW_IMAGE" > "$TMP/new_packages"

HAVE_OLD=false
if [ -n "$OLD_IMAGE" ] && docker pull -q "$OLD_IMAGE" > /dev/null 2>&1; then
    version_rows "$OLD_IMAGE" > "$TMP/old_versions"
    package_list "$OLD_IMAGE" > "$TMP/old_packages"
    HAVE_OLD=true
fi

CHANGED=true
if $HAVE_OLD && cmp -s "$TMP/old_versions" "$TMP/new_versions" &&
    cmp -s "$TMP/old_packages" "$TMP/new_packages"; then
    CHANGED=false
fi
if [ -n "${GITHUB_OUTPUT:-}" ]; then
    echo "changed=$CHANGED" >> "$GITHUB_OUTPUT"
fi

# Marks where generated notes start, so a re-run can replace them
echo "<!-- list_versions -->"
if [ -n "${REASONS:-}" ]; then
    echo "Automatic rebuild of $OLD_LABEL with upstream updates (no changes to the images' source)."
    echo ""
    printf '%s\n\n' "${REASONS%$'\n'}"
fi

echo "## Software Versions"
echo ""
if $HAVE_OLD; then
    echo "Software | $OLD_LABEL | $NEW_LABEL | Notes"
    echo "--- | --- | --- | ---"
    awk -F' [|] ' '
        NR == FNR { old[$1] = $2; next }
        {
            o = ($1 in old) ? old[$1] : "-"
            n = (o == $2) ? $2 : "**" $2 "**"
            print $1 " | " o " | " n " | " $3
        }
    ' "$TMP/old_versions" "$TMP/new_versions"
else
    echo "Software | $NEW_LABEL | Notes"
    echo "--- | --- | ---"
    cat "$TMP/new_versions"
fi
echo ""

if $HAVE_OLD; then
    join -a1 -a2 -e '-' -o 0,1.2,2.2 "$TMP/old_packages" "$TMP/new_packages" |
        awk '$2 != $3 { print "`" $1 "` | " $2 " | " $3 }' > "$TMP/package_changes"
    COUNT=$(wc -l < "$TMP/package_changes")
    echo "## Debian Package Changes"
    echo ""
    if [ "$COUNT" -eq 0 ]; then
        echo "No Debian package changes since $OLD_LABEL."
    else
        echo "<details><summary>$COUNT package(s) changed since $OLD_LABEL</summary>"
        echo ""
        echo "Package | $OLD_LABEL | $NEW_LABEL"
        echo "--- | --- | ---"
        cat "$TMP/package_changes"
        echo ""
        echo "</details>"
    fi
    echo ""
fi
