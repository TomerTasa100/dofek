#!/bin/zsh
# Builds Dofek.app next to this script. Needs only Xcode's Swift compiler.
set -e
cd "${0:A:h}"
app=Dofek.app/Contents
mkdir -p $app/MacOS
swiftc -O -wmo -swift-version 5 -target arm64-apple-macosx15.0 Sources/*.swift -o $app/MacOS/Dofek
cp Info.plist $app/Info.plist
codesign --force --sign - Dofek.app
echo "built $PWD/Dofek.app"
