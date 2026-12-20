VERSION := $(shell tr -d '[:space:]' < VERSION)

.PHONY: help test generate build release-dry-run release clean

help:
	@echo "BoseCtl v$(VERSION) targets:"
	@echo "  make test            Run C17 + Swift 6 unit tests"
	@echo "  make generate        Generate BoseCtl.xcodeproj via xcodegen"
	@echo "  make build           Build Debug BoseCtl.app"
	@echo "  make release-dry-run Build Release, package dist/ zip + SHA256SUMS"
	@echo "  make release         Build, tag, and publish GitHub Release (no CI)"
	@echo "  make clean           Remove generated build artifacts"

test:
	swift test --package-path Packages/BoseCore

generate:
	xcodegen generate

build: generate
	xcodebuild \
		-project BoseCtl.xcodeproj \
		-scheme BoseCtl \
		-configuration Debug \
		-destination 'platform=macOS,arch=arm64' \
		$(if $(wildcard Config/Local.xcconfig),-allowProvisioningUpdates,CODE_SIGNING_ALLOWED=NO) \
		build

release-dry-run:
	./scripts/release.sh --dry-run

release:
	./scripts/release.sh

clean:
	rm -rf build dist Packages/BoseCore/.build BoseCtl.xcodeproj
