#!/bin/sh
# Writes the "Published Packages" count from the Chocolatey profile to
# _data/chocolatey.yml, which about.html shows. Run from anywhere; used daily by
# the "Update Chocolatey count" workflow.
#
# The count is read from the profile page, not Chocolatey's API, because the API's
# count is different from the one people see when they follow the link. If the page
# changes and the count can't be found, this fails and leaves the file alone.
set -eu

cd "$(dirname "$0")/.."

url=https://community.chocolatey.org/profiles/cole.mike
page=$(curl -fsSL --retry 3 --max-time 30 "$url")

# The count is in the <h4> just before the "Published Packages" link
count=$(printf '%s\n' "$page" | awk '
  /<h4/ { value = $0; gsub(/<[^>]*>|[ \t\r,]/, "", value) }
  /id="profilePackagesLink"/ { count = value }
  END { print count }
')

case "$count" in
  '' | 0* | *[!0-9]*)
    echo "Could not find the published package count on $url (got '$count')" >&2
    exit 1
    ;;
esac

mkdir -p _data
cat > _data/chocolatey.yml <<YAML
# Written by scripts/update-chocolatey-count.sh; don't edit by hand
published_packages: $count
YAML
echo "Published packages: $count"
