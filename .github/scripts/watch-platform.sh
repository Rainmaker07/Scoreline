#!/bin/bash
# Building the watch app needs the watchOS platform of the selected Xcode.
major=$(xcrun --sdk watchos --show-sdk-version | cut -d. -f1)
if xcrun simctl list runtimes | grep -q "watchOS $major"; then
  echo "watchOS $major is installed"
else
  xcodebuild -downloadPlatform watchOS
fi
