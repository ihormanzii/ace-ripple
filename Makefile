APP := builds/Derived/Build/Products/Release/Ace Ripple.app
SWIFTC := swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors
.PHONY: app test dmg lint format

app:
	sh Scripts/build-engine.sh "$(OUTPACE_SRC)"
	mkdir -p builds/Ripple.iconset
	$(SWIFTC) Sources/RippleMark.swift Scripts/Icon.swift -o builds/icon
	builds/icon
	iconutil -c icns builds/Ripple.iconset -o builds/Ripple.icns
	xcodebuild -quiet -project AceRipple.xcodeproj -scheme AceRipple -configuration Release \
	  -destination 'platform=macOS,arch=arm64' -derivedDataPath builds/Derived CODE_SIGNING_ALLOWED=NO \
	  OUTPACE_VERSION="$$(cat builds/engine/version)" build
	ditto builds/engine/licenses "$(APP)/Contents/Resources/Outpace"
	cp LICENSE builds/Ripple.icns "$(APP)/Contents/Resources/"
	cp builds/engine/outpace-bin "$(APP)/Contents/MacOS/outpace"
	xcrun strip -S "$(APP)/Contents/MacOS/Ace Ripple"
	codesign --force --sign - --timestamp=none "$(APP)/Contents/MacOS/outpace"
	codesign --force --sign - --timestamp=none "$(APP)"
	codesign --verify --strict --deep "$(APP)"
	python3 Scripts/check-paths.py "$(APP)/Contents/MacOS"

format:
	swift format --in-place --recursive Sources Scripts Tests Package.swift

lint:
	swift format lint --strict --recursive Sources Scripts Tests Package.swift

test:
	mkdir -p builds
	swift test -Xswiftc -warnings-as-errors
	$(SWIFTC) Tests/RelayHarness.swift Sources/Channel.swift Sources/Engine/LiveRelay.swift Sources/Engine/RelayViewer.swift Sources/Engine/RelayRequest.swift -o builds/relay-test
	python3 Tests/test-relay.py

dmg: app
	bash Scripts/package.sh "$(APP)"
