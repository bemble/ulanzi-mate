#!/usr/bin/env bash
# Prints the next version (first line) and the release notes (rest) for the
# commits since the last v1.x tag, grouped by Conventional Commit type.
# Usage: scripts/release-notes.sh [ref]   (default HEAD)
set -euo pipefail

cd "$(dirname "$0")/.."
REF="${1:-HEAD}"

LAST_TAG="$(git tag --list 'v1.*' --sort=-v:refname --merged "$REF" | grep -v -- '-' | head -1 || true)"
if [[ -z "$LAST_TAG" ]]; then
    VERSION="1.0"
    RANGE="$REF"
else
    MINOR="${LAST_TAG#v1.}"
    VERSION="1.$((MINOR + 1))"
    RANGE="$LAST_TAG..$REF"
fi

echo "$VERSION"

git log --no-merges --reverse --format='%s' "$RANGE" | awk '
function add(group, line) { items[group] = items[group] "- " line "\n" }
{
    if (match($0, /^[a-z]+(\([^)]*\))?!?: /)) {
        head = substr($0, 1, RLENGTH - 2); text = substr($0, RLENGTH + 1)
        type = head; scope = ""
        sub(/!$/, "", type)
        if (match(type, /\(.*\)/)) { scope = substr(type, RSTART + 1, RLENGTH - 2); type = substr(type, 1, RSTART - 1) }
        line = (scope != "" ? "**" scope ":** " : "") text
        if (type == "feat") add("feat", line)
        else if (type == "fix") add("fix", line)
        else if (type == "docs") add("docs", line)
        else add("other", line)
    } else add("other", $0)
}
END {
    split("feat fix docs other", order, " ")
    titles["feat"] = "Features"; titles["fix"] = "Fixes"; titles["docs"] = "Documentation"; titles["other"] = "Maintenance"
    for (i = 1; i <= 4; i++) if (items[order[i]] != "") printf "## %s\n\n%s\n", titles[order[i]], items[order[i]]
}'
