#!/bin/zsh
# Collects every text in the app into Localizable.xcstrings, so it can be translated in Xcode.
# Use: scripts/update-strings.sh   (translations you already made are kept)
set -e
cd "${0:A:h}/.."
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
OUT=${1:-$PWD/build}
CATALOG=SunsetVault/Resources/Localizable.xcstrings
[ -f $CATALOG ] || echo '{ "sourceLanguage" : "en", "strings" : {}, "version" : "1.0" }' > $CATALOG
FILES=("$OUT"/Build/Intermediates.noindex/SunsetVault.build/*/SunsetVault.build/Objects-normal/arm64/*.stringsdata(N))
(( $#FILES )) || { echo "Build the app first, then run this again."; exit 1 }
ARGS=(); for f in $FILES; do ARGS+=(--stringsdata $f); done
xcrun xcstringstool sync $CATALOG $ARGS
echo "$(python3 -c "import json;print(len(json.load(open('$CATALOG'))['strings']))") texts in $CATALOG"
