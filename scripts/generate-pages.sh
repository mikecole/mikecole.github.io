#!/bin/sh
# Generates the files Jekyll needs to build one page per tag (_tag/) and one
# page per month (_archive/). GitHub Pages does not run custom plugins, so these
# pages need source files. Run from the repository root; used by the deploy
# workflow and by docker-compose for local preview.
#
# Plain POSIX sh with awk/sed/sort only, so it also runs in the Alpine (BusyBox)
# image used for local development.
set -eu

cd "$(dirname "$0")/.."

rm -rf _tag _archive
mkdir -p _tag _archive

# Prints the value of a front matter key from each post. Only the block between
# the first two "---" lines is read, so text in a post's body never matches.
# A key with nothing after the colon is read as a multi-line list, printing
# each "- item" line below it.
front_matter() {
  awk -v key="$1" '
    { sub(/\r$/, "") }
    FNR == 1 { in_fm = ($0 ~ /^---[ \t]*$/); in_list = 0; next }
    !in_fm { next }
    /^---[ \t]*$/ { in_fm = 0; next }
    in_list {
      if ($0 ~ /^[ \t]*-[ \t]/) { sub(/^[ \t]*-[ \t]*/, ""); print; next }
      if ($0 ~ /^[ \t]*(#.*)?$/) next
      in_list = 0
    }
    index($0, key ":") == 1 {
      value = substr($0, length(key) + 2)
      sub(/^[ \t]+/, "", value)
      sub(/[ \t]+$/, "", value)
      if (value == "") in_list = 1; else print value
    }
  ' _posts/*
}

# Tags, in any of these forms:
#   tags: a b
#   tags: [a, b]
#   tags:
#     - a
#     - b
front_matter tags | tr -d "[],\"'" | tr -s ' \t' '\n\n' | sed '/^$/d' | sort | uniq -c |
while read -r count tag; do
  # A tag with a single post adds nothing over the post itself, so it's kept out
  # of the sitemap and search results (_layouts/default.html adds the noindex)
  sitemap=true
  if [ "$count" -lt 2 ]; then sitemap=false; fi
  printf -- '---\ntag: %s\nsitemap: %s\n---\n' "$tag" "$sitemap" > "_tag/$tag.md"
done

# Archive months: "date: 2024-07-05" -> 2024-07-01. Also kept out of search results.
front_matter date | tr -d "\"'" | cut -c1-7 | sort -u |
while read -r month; do
  printf -- '---\nmonth: %s-01\nsitemap: false\n---\n' "$month" > "_archive/$month-01.md"
done

echo "Generated $(ls _tag | wc -l | tr -d ' ') tag pages and $(ls _archive | wc -l | tr -d ' ') archive pages."
