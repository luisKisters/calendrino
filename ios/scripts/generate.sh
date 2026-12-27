#!/usr/bin/env bash
# Generates the Xcode project. XcodeGen does not know Icon Composer files,
# so the file type of AppIcon.icon is corrected afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
project=Calendrino.xcodeproj/project.pbxproj
sed -i '' 's/lastKnownFileType = folder; \(name = AppIcon.icon;\)/lastKnownFileType = folder.iconcomposer.icon; \1/' "$project"
grep -q 'folder.iconcomposer.icon' "$project" || { echo "error: AppIcon.icon was not found in the project" >&2; exit 1; }
