# Extra options for every Swift package command, such as --disable-sandbox.
SWIFT_FLAGS ?=
export SWIFT_FLAGS

# Xcode's own Swift, even if another one comes first on PATH.
SWIFT := xcrun swift

APPS := .build/test-apps

.PHONY: check build test apps package check-signing virtual-mac-check virtual-mac-app-check window-positions live-check-build live-check release clean

# Opens and moves no window, and creates no display.
check: build test apps window-positions live-check-build
	./Scripts/check-names.sh
	./Scripts/check-bad-options.sh "$(APPS)"
	./Scripts/check-gather-options.sh
	./Scripts/check-check-options.sh
	./Scripts/check-parktest-options.sh
	./Scripts/check-settings.sh
	./Scripts/check-log.sh
	./Scripts/check-window-positions.sh
	./Scripts/check-folders.sh
	./Scripts/check-skipped-list.sh
	./Scripts/check-package.sh
	./Scripts/check-release-scripts.sh
	./Scripts/check-release-here.sh
	./Scripts/check-virtual-mac.sh
	@echo "make check passed"

build:
	$(SWIFT) build $(SWIFT_FLAGS)

test:
	$(SWIFT) test $(SWIFT_FLAGS)

apps:
	./Scripts/make-test-apps.sh

# The installer package of gather-windows, without a signature, in .build/package. It installs nothing.
package:
	./Scripts/make-package.sh

# Signs the package of `make check` with certificates made for this test, in a temporary keychain. It takes seconds.
check-signing:
	./Scripts/check-signing.sh

# Makes a signed draft release of the tag TAG on this Mac, and asks before. Only for a person. See docs/releasing.md.
release:
	@./Scripts/release.sh "$$TAG"

# Does the waiting check of GitHub in a virtual Mac without a window, and deletes it. See docs/virtual-mac.md.
virtual-mac-check:
	./Scripts/virtual-mac.sh check

# The same for the waiting check of the app, OmniSpaceWM.
virtual-mac-app-check:
	./Scripts/virtual-mac.sh check-app

# Prints both positions of each window of one application, and moves nothing. See docs/testing.md.
window-positions:
	mkdir -p .build
	xcrun swiftc -swift-version 6 -default-isolation MainActor -warnings-as-errors Scripts/window-positions.swift -o .build/window-positions

live-check-build:
	mkdir -p .build
	xcrun swiftc -swift-version 6 -default-isolation MainActor -warnings-as-errors Scripts/live-check.swift -o .build/live-check

# Opens test windows on the screen. Add LIVE_FLAGS=--fullscreen to cover a display too.
live-check: apps live-check-build
	.build/live-check "$(APPS)" $(LIVE_FLAGS)

clean:
	$(SWIFT) package clean
	rm -rf "$(APPS)" .build/live-check .build/window-positions .build/package .build/package-check .build/package-source
