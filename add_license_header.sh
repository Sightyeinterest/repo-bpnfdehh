#!/usr/bin/env bash
#
# add_license_header.sh
#
# Adds a standard MIT license header to the top of all source code files
# in the repository. The script is idempotent: it will not add a header
# if one is already present.
#
# Usage:
#   ./add_license_header.sh [directory]
#
# If no directory is specified, defaults to the repository root
# (the directory containing this script).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_DIR="${1:-$SCRIPT_DIR}"

# ---------------------------------------------------------------------------
# License header text (derived from the MIT LICENSE file in this repo)
# ---------------------------------------------------------------------------
read -r -d '' LICENSE_TEXT << 'EOF' || true
MIT License

Copyright (c) 2026 Sightyeinterest

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
EOF

# A short fingerprint used to detect whether a header is already present.
FINGERPRINT="MIT License"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# Build a comment-wrapped header for a given comment style.
#   $1 = comment prefix for each line        (e.g. "//", "#", "--")
#   $2 = optional block-comment open string  (e.g. "/*")
#   $3 = optional block-comment close string (e.g. " */")
build_header() {
    local prefix="$1"
    local block_open="${2:-}"
    local block_close="${3:-}"
    local header=""

    if [[ -n "$block_open" ]]; then
        header+="$block_open"$'\n'
    fi

    while IFS= read -r line; do
        if [[ -z "$line" ]]; then
            header+="$prefix"$'\n'
        else
            header+="$prefix $line"$'\n'
        fi
    done <<< "$LICENSE_TEXT"

    if [[ -n "$block_close" ]]; then
        header+="$block_close"$'\n'
    fi

    # Trailing blank line to separate header from code
    header+=$'\n'
    printf '%s' "$header"
}

# Prepend header to a file, preserving shebangs and encoding declarations.
#   $1 = file path
#   $2 = header string
prepend_header() {
    local file="$1"
    local header="$2"
    local tmp
    tmp="$(mktemp)"

    local first_line
    first_line="$(head -n1 "$file")"

    local preserved=""
    local skip=0

    # Preserve shebang line
    if [[ "$first_line" == "#!"* ]]; then
        preserved+="$first_line"$'\n'
        skip=1
        # Check second line for encoding (Python: # -*- coding: ... -*-)
        local second_line
        second_line="$(sed -n '2p' "$file")"
        if [[ "$second_line" =~ ^#.*coding[:=] ]]; then
            preserved+="$second_line"$'\n'
            skip=2
        fi
    fi

    {
        if [[ -n "$preserved" ]]; then
            printf '%s' "$preserved"
            printf '\n'
        fi
        printf '%s\n\n' "$header"
        tail -n +"$((skip + 1))" "$file"
    } > "$tmp"

    mv "$tmp" "$file"
}

# ---------------------------------------------------------------------------
# File-type -> comment style mapping
# ---------------------------------------------------------------------------
# Returns the header string for a given file extension.
header_for_ext() {
    local ext="$1"
    case "$ext" in
        py|rb|sh|bash|zsh|pl|pm|r|R|yaml|yml|toml|cfg|ini|conf|cgi|rake|gemspec)
            build_header "#"
            ;;
        js|jsx|ts|tsx|go|rs|java|c|h|cpp|hpp|cc|cxx|cs|swift|kt|kts|scala|groovy|dart|m|mm|proto)
            build_header " *" "/*" " */"
            ;;
        html|xml|svg|xsl|xsd|xhtml|vue)
            build_header "  " "<!--" "-->"
            ;;
        css|scss|sass|less)
            build_header " *" "/*" " */"
            ;;
        lua|hs)
            build_header "--"
            ;;
        sql)
            build_header "--"
            ;;
        ex|exs|erl|hrl)
            build_header "#"
            ;;
        php)
            build_header " *" "/*" " */"
            ;;
        *)
            return 1
            ;;
    esac
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

added=0
skipped=0
unsupported=0

while IFS= read -r -d '' file; do
    # Skip hidden directories (e.g. .git), node_modules, vendor, etc.
    case "$file" in
        */.git/*|*/node_modules/*|*/vendor/*|*/__pycache__/*|*/dist/*|*/build/*|*.min.js|*.min.css)
            continue
            ;;
    esac

    # Skip this script itself, LICENSE, and README
    base="$(basename "$file")"
    case "$base" in
        add_license_header.sh|LICENSE|LICENSE.*|README|README.*)
            continue
            ;;
    esac

    # Determine extension
    ext="${base##*.}"
    if [[ "$ext" == "$base" ]]; then
        # No extension – try shebang detection
        first="$(head -c 128 "$file" 2>/dev/null)" || continue
        if [[ "$first" == *"/bin/bash"* || "$first" == *"/bin/sh"* || "$first" == *"/bin/zsh"* ]]; then
            ext="sh"
        elif [[ "$first" == *"/bin/python"* || "$first" == *"/usr/bin/env python"* ]]; then
            ext="py"
        elif [[ "$first" == *"/bin/ruby"* || "$first" == *"/usr/bin/env ruby"* ]]; then
            ext="rb"
        elif [[ "$first" == *"/bin/perl"* || "$first" == *"/usr/bin/env perl"* ]]; then
            ext="pl"
        else
            ((unsupported++)) || true
            continue
        fi
    fi

    # Get the header for this file type
    header="$(header_for_ext "$ext" 2>/dev/null)" || {
        ((unsupported++)) || true
        continue
    }

    # Check if header is already present (fingerprint check)
    if head -n 30 "$file" | grep -qF "$FINGERPRINT"; then
        ((skipped++)) || true
        continue
    fi

    prepend_header "$file" "$header"
    echo "  Added header: $file"
    ((added++)) || true

done < <(find "$TARGET_DIR" -type f -print0)

echo ""
echo "=== License Header Summary ==="
echo "  Added:       $added"
echo "  Skipped:     $skipped (already had header)"
echo "  Unsupported: $unsupported (unknown file type)"
echo "  Done."
