#!/bin/sh
# app-notes.sh VERSION FILE...: cuts each changelog inside a built app down to that version's section, all What's New
# shows of it. A beta's version counts as its release's. A file without the section stays as it is.
set -eu
version=${1%%-*}
shift
for file in "$@"; do
  cut=$(awk -v head="## [$version]" 'index($0, "## [") == 1 { on = index($0, head) == 1 } on' "$file")
  [ -n "$cut" ] && printf '%s\n' "$cut" > "$file"
done
exit 0
