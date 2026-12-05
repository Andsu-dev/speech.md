#!/bin/zsh
set -euo pipefail

cd "${0:A:h:h}"
version=$(plutil -extract CFBundleShortVersionString raw App/Info.plist)
git tag "v$version"
git push origin "v$version"
