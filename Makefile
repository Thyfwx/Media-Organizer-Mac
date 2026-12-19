# Media Organizer — workflow helper
# Run `make help` to see all targets.
#
# DerivedData strategy: we DO NOT pass `-derivedDataPath`. That makes xcodebuild
# use Xcode's default location (~/Library/Developer/Xcode/DerivedData/...),
# which is the SAME directory Xcode itself uses for this project. So:
#   • You build in Xcode → I can read your errors via `make errors`.
#   • I build via `make build` → Xcode sees my artifacts.
#   • Neither of us trashes the other's intermediates.
# Default is also outside ~/Documents/, so the iCloud SQLite I/O bug is moot.

SCHEME   := Media Organizer
PROJECT  := Media Organizer.xcodeproj
CONFIG   := Debug

# Xcode's DerivedData dir for this project (name + hash). Resolved at recipe time.
SHARED_DD = $$(xcodebuild -project "$(PROJECT)" -scheme "$(SCHEME)" -showBuildSettings 2>/dev/null | awk -F' = ' '/^[[:space:]]*OBJROOT =/ {print $$2; exit}' | sed 's|/Build/Intermediates.noindex||')

APP_PATH = $$(xcodebuild -project "$(PROJECT)" -scheme "$(SCHEME)" -configuration $(CONFIG) -showBuildSettings 2>/dev/null | awk -F' = ' '/^[[:space:]]*BUILT_PRODUCTS_DIR =/ {print $$2; exit}')/Media Organizer.app

.PHONY: help build run clean icons refresh-icon-cache logs lint format unused bs errors errors-html where all-checks

help:
	@echo "Build & run"
	@echo "  build              - xcodebuild | xcbeautify (shares Xcode's DerivedData)"
	@echo "  run                - build + open the .app"
	@echo "  clean              - clean shared DerivedData"
	@echo "  where              - print the shared DerivedData path"
	@echo ""
	@echo "Errors & inspection"
	@echo "  errors             - parse latest build log (Xcode or CLI), list errors/warnings"
	@echo "  errors-html        - same, but write an HTML report and open it"
	@echo "  logs               - tail Console for the app at runtime"
	@echo ""
	@echo "Icon work"
	@echo "  icons              - regenerate all AppIcon PNGs into Assets.xcassets"
	@echo "  refresh-icon-cache - kill Dock/Finder so icon changes show"
	@echo ""
	@echo "Code quality"
	@echo "  lint               - swiftlint"
	@echo "  format             - swiftformat (writes changes)"
	@echo "  unused             - periphery dead-code scan"
	@echo "  bs                 - regenerate buildServer.json for sourcekit-lsp"
	@echo "  all-checks         - lint + build + unused"

build:
	@xcodebuild -project "$(PROJECT)" -scheme "$(SCHEME)" -configuration $(CONFIG) build 2>&1 | xcbeautify

run: build
	@open "$(APP_PATH)"

clean:
	@xcodebuild -project "$(PROJECT)" -scheme "$(SCHEME)" clean 2>&1 | xcbeautify

where:
	@echo "Shared DerivedData: $(SHARED_DD)"
	@echo "App artifact:       $(APP_PATH)"

errors:
	@LATEST=$$(ls -t "$(SHARED_DD)/Logs/Build/"*.xcactivitylog 2>/dev/null | head -1); \
	if [ -z "$$LATEST" ]; then \
		echo "❌  No build logs yet. Build in Xcode or run 'make build' first."; \
		exit 1; \
	fi; \
	echo "Parsing: $$LATEST"; \
	echo ""; \
	xclogparser parse --file "$$LATEST" --reporter issues --output /tmp/xc_issues.json 2>&1; \
	if [ -s /tmp/xc_issues.json ]; then \
		python3 -c "import json,sys; d=json.load(open('/tmp/xc_issues.json')); \
e=d.get('errors',[]); w=d.get('warnings',[]); \
print(f'❌ {len(e)} error(s), ⚠️  {len(w)} warning(s)'); \
[print(f'  ERROR  {i.get(\"documentURL\",\"\").split(\"/\")[-1]}:{i.get(\"startingLineNumber\",0)} — {i.get(\"title\",\"\")}') for i in e]; \
[print(f'  WARN   {i.get(\"documentURL\",\"\").split(\"/\")[-1]}:{i.get(\"startingLineNumber\",0)} — {i.get(\"title\",\"\")}') for i in w]"; \
	else \
		echo "(no issues file produced)"; \
	fi

errors-html:
	@LATEST=$$(ls -t "$(SHARED_DD)/Logs/Build/"*.xcactivitylog 2>/dev/null | head -1); \
	if [ -z "$$LATEST" ]; then \
		echo "No build logs yet. Build in Xcode or run 'make build' first."; \
		exit 1; \
	fi; \
	xclogparser parse --file "$$LATEST" --reporter html --output /tmp/xc_report 2>&1; \
	open /tmp/xc_report/index.html 2>/dev/null || open /tmp/xc_report

icons:
	@swift "Scripts/generate_icons.swift"

refresh-icon-cache:
	@osascript "Scripts/Force_Refresh_Icon_Cache.applescript"

logs:
	@log stream --process "Media Organizer" --level debug

lint:
	@swiftlint lint --quiet "Media Organizer"

format:
	@swiftformat "Media Organizer"

unused:
	@periphery scan --project "$(PROJECT)" --schemes "$(SCHEME)" --targets "Media Organizer" --quiet

bs:
	@xcode-build-server config -scheme "$(SCHEME)" -project "$(PROJECT)"

all-checks: lint build unused
	@echo "✅ All checks complete"
