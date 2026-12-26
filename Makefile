# Extra options for every Swift package command, such as --disable-sandbox.
SWIFT_FLAGS ?=
export SWIFT_FLAGS

# Xcode's own Swift, even if another one comes first on PATH.
SWIFT := xcrun swift

APPS := .build/test-apps

.PHONY: check build test apps package check-signing live-check-build live-check clean

# Opens and moves no window, and creates no display.
check: build test apps live-check-build
	./Scripts/check-names.sh
	./Scripts/check-bad-options.sh "$(APPS)"
	./Scripts/check-gather-options.sh
	./Scripts/check-check-options.sh
	./Scripts/check-parktest-options.sh
	./Scripts/check-settings.sh
	./Scripts/check-log.sh
	./Scripts/check-folders.sh
	./Scripts/check-skipped-list.sh
	./Scripts/check-package.sh
	./Scripts/check-release-scripts.sh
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

live-check-build:
	mkdir -p .build
	xcrun swiftc -swift-version 6 -default-isolation MainActor -warnings-as-errors Scripts/live-check.swift -o .build/live-check

# Opens test windows on the screen. Add LIVE_FLAGS=--fullscreen to cover a display too.
live-check: apps live-check-build
	.build/live-check "$(APPS)" $(LIVE_FLAGS)

clean:
	$(SWIFT) package clean
	rm -rf "$(APPS)" .build/live-check .build/package .build/package-check .build/package-source
