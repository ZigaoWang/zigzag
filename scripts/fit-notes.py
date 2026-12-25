#!/usr/bin/env python3
"""Prints release notes short enough for a GitHub release, which takes 125,000 characters.

Longer ones end at a whole point, then link to the full changelog: fit-notes.py NOTES.md URL
"""
import sys

LIMIT = 120_000


def fit(notes, url, limit=LIMIT):
    if len(notes) <= limit:
        return notes
    kept, size = [], 0
    for line in notes.split("\n"):
        size += len(line) + 1
        if size > limit:
            break
        kept.append(line)
    # No heading left with nothing under it.
    while kept and (not kept[-1].strip() or kept[-1].startswith("#")):
        kept.pop()
    return "\n".join(kept) + f"\n\nThere's more than fits here: [the full changelog]({url}) has every change.\n"


if __name__ == "__main__":
    print(fit(open(sys.argv[1], encoding="utf-8").read(), sys.argv[2]), end="")
