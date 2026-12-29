.DEFAULT_GOAL := help

APP_BIN := build/EggControl.app/Contents/MacOS/EggControl

.PHONY: help build universal install test lint audit clean

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-12s %s\n", $$1, $$2}'

build: ## Build EggControl.app for current architecture and run self-tests
	./build.sh

universal: ## Build universal (arm64 + x86_64) EggControl.app
	ARCH=universal ./build.sh

install: ## Build, test, and install to /Applications/EggControl.app
	./build.sh --install

test: ## Run protocol and localization self-tests
	@if [ ! -x "$(APP_BIN)" ]; then ./build.sh; else "$(APP_BIN)" --self-test; fi

lint: ## Run available static analyzers (shellcheck, actionlint, swiftlint)
	shellcheck build.sh
	@if command -v actionlint >/dev/null 2>&1; then actionlint; else echo "skip: actionlint not installed"; fi
	@if command -v swiftlint >/dev/null 2>&1; then \
		if [ -z "$${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then \
			DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swiftlint lint --strict; \
		else \
			swiftlint lint --strict; \
		fi; \
	else echo "skip: swiftlint not installed"; fi

audit: ## Run build, tests, and static checks
	$(MAKE) lint
	$(MAKE) build

clean: ## Remove build artifacts
	rm -rf build
