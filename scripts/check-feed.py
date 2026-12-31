#!/usr/bin/env python3
"""Check the proposed build against a live Sparkle feed and print its highest release target."""
import re
import sys
import xml.etree.ElementTree as ET

SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"


def field(item, name):
    key = SPARKLE + name
    values = set()
    for node in item.findall(key):
        if len(node):
            raise ValueError(f"invalid {name}")
        values.add((node.text or "").strip())
    for enclosure in item.findall("enclosure"):
        if key in enclosure.attrib:
            values.add(enclosure.attrib[key].strip())
    if len(values) != 1:
        raise ValueError(f"missing or conflicting {name}")
    return values.pop()


def check_feed(xml, build):
    if not re.fullmatch(r"[1-9][0-9]*", build):
        raise ValueError("invalid CURRENT_PROJECT_VERSION")
    root = ET.fromstring(xml)
    items = root.findall("./channel/item")
    if root.tag != "rss" or not items:
        raise ValueError("expected an RSS feed with releases")
    targets = []
    for item in items:
        if item.find("enclosure") is None:
            raise ValueError("missing release enclosure")
        published = field(item, "version")
        if not re.fullmatch(r"[1-9][0-9]*", published):
            raise ValueError("invalid feed build number")
        if int(build) <= int(published):
            raise ValueError(f"build {build} must be higher than published build {published}")
        match = re.fullmatch(r"([0-9]+(?:\.[0-9]+)*)(?:-beta\.[0-9]+)?", field(item, "shortVersionString"))
        if not match:
            raise ValueError("invalid release version")
        targets.append(tuple(map(int, match[1].split("."))))
    return ".".join(map(str, max(targets)))


if __name__ == "__main__":
    try:
        print(check_feed(sys.stdin.buffer.read(), sys.argv[1]))
    except (ValueError, ET.ParseError) as error:
        sys.exit(str(error))
