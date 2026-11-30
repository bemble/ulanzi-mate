.PHONY: bootstrap build test lint format check app run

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
