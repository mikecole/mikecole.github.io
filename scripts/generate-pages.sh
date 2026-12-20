#!/bin/sh
# Generates the files Jekyll needs to build one page per tag (_tag/) and one
# page per month (_archive/). GitHub Pages does not run custom plugins, so these
# pages need source files. Run from the repository root; used by the deploy
# workflow and by docker-compose for local preview.
#
# Plain POSIX sh with sed/sort only, so it also runs in the Alpine (BusyBox)
# image used for local development.
set -eu

cd "$(dirname "$0")/.."

rm -rf _tag _archive
mkdir -p _tag _archive

# Prints the value of a front matter key from each post. Only the block between
# the first two "---" lines is read, so text in a post's body never matches.
front_matter() {
  for post in _posts/*; do
    sed -n "1{/^---/!q;};1d;/^---/q;s/^$1:[[:space:]]*//p" "$post"
  done
}

# Tags: "tags: a b" (also accepts "tags: [a, b]")
front_matter tags | tr -d '[],' | tr -s ' \t' '\n\n' | sed '/^$/d' | sort -u |
while read -r tag; do
  printf -- '---\ntag: %s\n---\n' "$tag" > "_tag/$tag.md"
done

# Archive months: "date: 2024-07-05" -> 2024-07-01
front_matter date | tr -d "\"'" | cut -c1-7 | sort -u |
while read -r month; do
  printf -- '---\nmonth: %s-01\n---\n' "$month" > "_archive/$month-01.md"
done

echo "Generated $(ls _tag | wc -l | tr -d ' ') tag pages and $(ls _archive | wc -l | tr -d ' ') archive pages."
