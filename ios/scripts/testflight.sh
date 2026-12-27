#!/usr/bin/env bash
# Archives the app and uploads it to TestFlight. The first archive must be done once in
# Xcode by an Admin, because it registers the bundle IDs and the app record.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
: "${ASC_KEY_ID:?set the App Store Connect API key ID}"
: "${ASC_ISSUER_ID:?set the App Store Connect issuer ID}"
: "${ASC_KEY_PATH:=$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"
auth=(-allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH"
      -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

scripts/generate.sh
xcodebuild archive -project Calendrino.xcodeproj -scheme Calendrino -quiet \
  -destination 'generic/platform=iOS' -archivePath build/Calendrino.xcarchive "${auth[@]}"
xcodebuild -exportArchive -archivePath build/Calendrino.xcarchive -quiet \
  -exportOptionsPlist ExportOptions.plist -exportPath build/export "${auth[@]}"
echo "Uploaded. TestFlight needs about 10 minutes to process the build."
