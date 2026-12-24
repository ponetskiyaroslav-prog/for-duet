#!/bin/sh
# Xcode 26 and later ship without the Metal compiler, and Xcode Cloud machines may not have it.
# "xcodebuild -showComponent" can say it is there when it isn't, so the compiler itself is asked.
set -e
[ "$CI_XCODEBUILD_ACTION" = "test-without-building" ] && exit 0

major=$(xcodebuild -version | awk 'NR == 1 { split($2, v, "."); print v[1] }')
[ "${major:-0}" -lt 26 ] && exit 0

if xcrun metal --version > /dev/null 2>&1; then
    echo "Metal compiler is installed"
    exit 0
fi
for attempt in 1 2 3; do
    echo "Downloading the Metal compiler, attempt $attempt"
    xcodebuild -downloadComponent MetalToolchain || true
    if xcrun metal --version; then exit 0; fi
    sleep 10
done
echo "error: the Metal compiler could not be installed"
exit 1
