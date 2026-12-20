TEST_ARGS ?=

build:
	@swift build

release:
	@swift build --configuration release --disable-sandbox

format:
	@swift format format -r -i Sources Tests Package.swift

lint: lint-core-imports
	@swift format lint --strict -r Sources Tests Package.swift

# SwmCore holds pure tiling logic, so it may import only Foundation and CoreGraphics.
lint-core-imports:
	@if grep -rnE '^[[:space:]]*(@[[:alnum:]_]+[[:space:]]+)*import[[:space:]]' Sources/SwmCore \
		| grep -vE ':[[:space:]]*import (Foundation|CoreGraphics)$$'; then \
		echo "error: Sources/SwmCore may import only Foundation and CoreGraphics" >&2; \
		exit 1; \
	fi

test:
	@swift test --parallel --disable-xctest $(TEST_ARGS)

clean:
	@swift package clean

.DEFAULT_GOAL := build
.PHONY: build release format lint lint-core-imports test clean
