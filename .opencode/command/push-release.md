---
description: Bump version, create a git tag, and push release
---

## Context

- Current branch: !`git branch --show-current`
- Latest tag: !`git describe --tags --abbrev=0 2>/dev/null || echo "No tags found"`
- Recent commits: !`git log --oneline -5`

## Your task

Create a new version, tag it, and push to trigger the release workflow.

**Required argument**: Version bump type (`patch`, `minor`, or `major`)

Example: `/push-release patch`

### Steps

1. **Parse the argument**: Extract the bump type from `$ARGUMENTS` (e.g., `patch`, `minor`, `major`)

2. **Get current version**:
   - Run `git describe --tags --abbrev=0` to get the latest tag (e.g., `v1.2.1`)
   - Extract the semantic version and suffix (e.g., `1.2.1` and no suffix)

3. **Bump the version**:
   - Parse the current version (e.g., `1.2.1`)
   - Apply the bump type:
     - `patch`: increment patch (1.2.1 → 1.2.2)
     - `minor`: increment minor, reset patch (1.2.1 → 1.3.0)
     - `major`: increment major, reset minor and patch (1.2.1 → 2.0.0)
   - Keep the current tag's prerelease suffix if it has one. Otherwise add none

4. **Create and push tag**:
   - Run `git tag v<new-version>` (e.g., `git tag v1.2.2`)
   - Run `git push origin v<new-version>` to trigger the release workflow

5. **Report**: Show the new version tag and confirm the release has been initiated.
