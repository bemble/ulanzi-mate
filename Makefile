.PHONY: bootstrap build test lint format check app run install release

bootstrap:
	brew list swiftformat >/dev/null 2>&1 || brew install swiftformat
	brew list swiftlint >/dev/null 2>&1 || brew install swiftlint

build:
	swift build

test:
	swift test

lint:
	swiftformat --lint .
	swiftlint lint --strict --quiet

format:
	swiftformat .

check: lint build test

app:
	scripts/bundle-app.sh

run: app
	open ".build/Ulanzi Mate.app"

# Replaces /Applications/Ulanzi Mate.app with a fresh build and relaunches it.
install: app
	-pkill -x UlanziMate
	rm -rf "/Applications/Ulanzi Mate.app"
	ditto ".build/Ulanzi Mate.app" "/Applications/Ulanzi Mate.app"
	open "/Applications/Ulanzi Mate.app"

# Universal, signed release zip in .build/ (CI runs this on a v1.x tag).
release:
	scripts/release.sh $(VERSION)
