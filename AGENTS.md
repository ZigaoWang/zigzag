# Swift formatting

Run `scripts/check-swift-format.sh` before pushing. Use `xcrun swift-format format --in-place <file>`
on files the check flags, then review the diff and run the check again. The rollout is per target.
Keep unrelated formatting out of changes to the browser and its tests. See
[Swift formatting in CONTRIBUTING.md](CONTRIBUTING.md#swift-formatting) for the current scope and Xcode version.
