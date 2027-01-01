#!/bin/sh
# ./release.sh device   签名并装到已连接的 iPhone
# ./release.sh upload   打包上传 TestFlight
set -eu
cd "$(dirname "$0")"
. ./release.env
AUTH="-allowProvisioningUpdates -authenticationKeyID $ASC_KEY_ID -authenticationKeyIssuerID $ASC_ISSUER_ID -authenticationKeyPath $HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8"
xcodegen generate --quiet
case "${1:-}" in
device)
	xcodebuild -quiet -project Vitals.xcodeproj -scheme Vitals -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build/dd-device $AUTH build
	xcrun devicectl device install app --device "$DEVICE" build/dd-device/Build/Products/Release-iphoneos/VitalsStatus.app
	;;
upload)
	xcodebuild -quiet -project Vitals.xcodeproj -scheme Vitals -configuration Release -destination 'generic/platform=iOS' -archivePath build/Vitals.xcarchive CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" $AUTH archive
	xcodebuild -exportArchive -archivePath build/Vitals.xcarchive -exportPath build/export -exportOptionsPlist ExportOptions.plist $AUTH
	;;
*)
	sed -n 2,3p "$0"; exit 1 ;;
esac
