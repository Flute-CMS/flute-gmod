#!/bin/sh
# Builds dist/FluteGModConnect-<version>.zip: one addon folder for garrysmod/addons/.
set -e
cd "$(dirname "$0")/.."
VERSION=$(sed -n 's/^Flute.VERSION = "\(.*\)"$/\1/p' lua/flute/sv/init.lua)
[ -n "$VERSION" ] || { echo "no Flute.VERSION in lua/flute/sv/init.lua"; exit 1; }
if [ -n "$1" ] && [ "$1" != "$VERSION" ]; then
	echo "tag $1 does not match Flute.VERSION $VERSION"
	exit 1
fi
STAGE=.tmp/package/flute_connect
rm -rf .tmp/package
rm -f "dist/FluteGModConnect-$VERSION.zip"
mkdir -p "$STAGE" dist
cp -R lua addon.json ../LICENSE ../docs/connect/README.md ../docs/connect/README.ru.md "$STAGE/"
find "$STAGE/lua/tests" -name '*.lua' -delete
find "$STAGE/lua" -type d -empty -delete
(cd .tmp/package && zip -qr "../../dist/FluteGModConnect-$VERSION.zip" flute_connect)
echo "dist/FluteGModConnect-$VERSION.zip"
