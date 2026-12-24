#!/bin/zsh
# Refreshes Zigzag's built-in ad and tracker blocking from EasyList, EasyPrivacy and EasyList China (the Chinese
# supplement every major blocker ships; its rules only match Chinese sites).
#
# The lists are converted to WebKit content-blocker rules with AdGuard's SafariConverterLib, run here as a
# separate tool (it is GPL-3.0; only its output ships in the app). The result is two rule lists, compressed, in
# Zigzag/Resources/Blocklists: what pages may not load, and what's hidden on them. Run it before a release; commit
# what it writes.
#
#   scripts/update_blocklists.sh            # refresh the lists
#   scripts/update_blocklists.sh --check    # only say whether they're recent enough to release
set -euo pipefail

repo=${0:A:h:h}
out=$repo/Zigzag/Resources/Blocklists
if [[ ${1:-} == --check ]]; then
  made=$(plutil -extract easylist raw -o - $out/blocklist.info.json)
  days=$(( ($(date +%s) - $(date -ju -f %Y%m%d%H%M $made +%s)) / 86400 ))
  echo "Ad blocking lists: $days days old"
  exit $(( days > 14 ))
fi
tools=${ZIGZAG_TOOLS:-$HOME/Library/Caches/Zigzag-build}
converter_version=v4.3.1
converter=$tools/SafariConverterLib-$converter_version/.build/release/ConverterTool
# Zigzag's minimum macOS is 15.4, which ships Safari 18.4's content blocker.
safari_version=18.4
# WebKit refuses a rule list longer than this.
max_rules=150000

if [[ ! -x $converter ]]; then
  echo "Building SafariConverterLib $converter_version…"
  mkdir -p $tools
  rm -rf $tools/SafariConverterLib-$converter_version
  git -c advice.detachedHead=false clone -q --depth 1 --branch $converter_version https://github.com/AdguardTeam/SafariConverterLib.git $tools/SafariConverterLib-$converter_version
  (cd $tools/SafariConverterLib-$converter_version && swift build -c release --product ConverterTool >/dev/null 2>&1)
fi

work=$(mktemp -d)
trap 'rm -rf $work' EXIT

echo "Downloading lists…"
curl -fsSL --retry 4 --retry-all-errors --retry-delay 3 https://easylist.to/easylist/easylist.txt -o $work/easylist.txt
curl -fsSL --retry 4 --retry-all-errors --retry-delay 3 https://easylist.to/easylist/easyprivacy.txt -o $work/easyprivacy.txt
curl -fsSL --retry 4 --retry-all-errors --retry-delay 3 https://easylist-downloads.adblockplus.org/easylistchina.txt -o $work/easylistchina.txt
version() { grep -m1 '^! Version:' $1 | sed 's/^! Version: *//' }

echo "Converting…"
cat $work/easylist.txt $work/easyprivacy.txt $work/easylistchina.txt > $work/combined.txt
$converter convert -s $safari_version --input-path $work/combined.txt \
  --safari-rules-json-path $work/blocklist.json --advanced-blocking-rules-path $work/advanced.txt >/dev/null

# A rule without types is for what pages load, but WebKit stops a page at that address too, like a newsletter's click
# tracker. So an exception opens every page, and the rules meant for pages ("document" is their only type) come after
# it. An exception cancels every rule before it in its list, so the hiding rules get a list of their own.
counts=($(python3 -I - $work/blocklist.json $work/blocking.json $work/hiding.json <<'PYTHON'
import json, sys

source, blocking_path, hiding_path = sys.argv[1:]
rules = json.load(open(source))
OTHER_TYPES = ["image", "style-sheet", "script", "font", "media", "raw", "svg-document", "popup", "csp-report"]


def is_block(rule):
    return rule["action"]["type"] == "block"


def is_for_pages(rule):
    return rule["trigger"].get("resource-type") == ["document"]


def sparing_pages(rule):
    """A rule that comes after the exceptions, without the page itself: other types, then documents in frames."""
    trigger = rule["trigger"]
    types = trigger.get("resource-type", OTHER_TYPES + ["document"])
    if not is_block(rule) or is_for_pages(rule) or "document" not in types:
        return [rule]
    parts = [{**trigger, "resource-type": [name for name in types if name != "document"]}]
    if "child-frame" in trigger.get("load-context", ["child-frame"]):
        parts.append({**trigger, "resource-type": ["document"], "load-context": ["child-frame"]})
    return [{**rule, "trigger": part} for part in parts]


network = [rule for rule in rules if rule["action"]["type"] != "css-display-none"]
first = next(i for i, rule in enumerate(network) if is_block(rule))
last = next((i for i in range(first, len(network)) if not is_block(network[i])), len(network))
blocks = network[first:last]
pages_open = {"trigger": {"url-filter": ".*", "resource-type": ["document"], "load-context": ["top-frame"]},
              "action": {"type": "ignore-previous-rules"}}
blocking = ([rule for rule in blocks if not is_for_pages(rule)] + [pages_open]
            + [rule for rule in blocks if is_for_pages(rule)]
            + [part for rule in network[last:] for part in sparing_pages(rule)])
hiding = [rule for rule in rules if not is_block(rule)]
for path, result in ((blocking_path, blocking), (hiding_path, hiding)):
    with open(path, "w", encoding="utf-8") as file:
        json.dump(result, file, ensure_ascii=False, separators=(",", ":"))
    print(len(result))
PYTHON
))
for count in $counts; do
  if (( count > max_rules )); then
    echo "A list has $count rules, more than WebKit's $max_rules. Split it before shipping." >&2
    exit 1
  fi
done

mkdir -p $out
compression_tool -encode -a lzfse -i $work/blocking.json -o $out/blocklist.json.lzfse
compression_tool -encode -a lzfse -i $work/hiding.json -o $out/blocklist.hiding.json.lzfse
cat > $out/blocklist.info.json <<JSON
{
  "easylist": "$(version $work/easylist.txt)",
  "easyprivacy": "$(version $work/easyprivacy.txt)",
  "easylistchina": "$(version $work/easylistchina.txt)",
  "blocking": $counts[1],
  "hiding": $counts[2],
  "safari": "$safari_version",
  "converter": "SafariConverterLib $converter_version"
}
JSON
echo "Wrote $counts[1] blocking and $counts[2] hiding rules ($(du -ch $out/*.lzfse | tail -1 | cut -f1) compressed) to ${out#$repo/}"
