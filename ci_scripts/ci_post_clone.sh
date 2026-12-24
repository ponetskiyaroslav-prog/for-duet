#!/bin/sh
# Xcode Cloud runs this right after it clones the repository. No keys or passwords are used here.
# Nothing in this folder is specific to one app, so it can be copied as is to another project.
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"

# The Apple team stays out of the repository: the build takes it from Xcode Cloud.
if [ -n "$CI_TEAM_ID" ]; then
    find . -name project.pbxproj -not -path './.git/*' -exec \
        sed -i '' "s/DEVELOPMENT_TEAM = \"\";/DEVELOPMENT_TEAM = $CI_TEAM_ID;/" {} +
    echo "Team set for signing"
fi

# Workflows named "Default..." or "TestFlight..." build the tester version (see BuildFlavor.swift, if the app has one).
# Any other name, such as "App Store", builds the real one.
case "$CI_WORKFLOW" in
    Default*|TestFlight*)
        find . -name BuildFlavor.swift -not -path './.git/*' -exec \
            sed -i '' 's/isInternalTest = false/isInternalTest = true/' {} +
        echo "Tester build, workflow $CI_WORKFLOW" ;;
    *)  echo "Release build, workflow $CI_WORKFLOW" ;;
esac
