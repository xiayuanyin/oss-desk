.PHONY: build test app run clean icon

BUILD_DIR := .build
APP_DIR := dist/OSSDesk.app
CONTENTS := $(APP_DIR)/Contents

build:
	swift build -c release

test:
	swift test

icon:
	mkdir -p $(BUILD_DIR)/AppIcon.iconset
	swift Scripts/make-icon.swift $(BUILD_DIR)/AppIcon-1024.png
	sips -z 16 16 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_16x16.png >/dev/null
	sips -z 32 32 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_16x16@2x.png >/dev/null
	sips -z 32 32 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_32x32.png >/dev/null
	sips -z 64 64 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_32x32@2x.png >/dev/null
	sips -z 128 128 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_128x128.png >/dev/null
	sips -z 256 256 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_128x128@2x.png >/dev/null
	sips -z 256 256 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_256x256.png >/dev/null
	sips -z 512 512 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_256x256@2x.png >/dev/null
	sips -z 512 512 $(BUILD_DIR)/AppIcon-1024.png --out $(BUILD_DIR)/AppIcon.iconset/icon_512x512.png >/dev/null
	cp $(BUILD_DIR)/AppIcon-1024.png $(BUILD_DIR)/AppIcon.iconset/icon_512x512@2x.png
	iconutil -c icns $(BUILD_DIR)/AppIcon.iconset -o $(BUILD_DIR)/AppIcon.icns

app: build icon
	rm -rf $(APP_DIR)
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	cp $(BUILD_DIR)/release/OSSDesk $(CONTENTS)/MacOS/OSSDesk
	cp $(BUILD_DIR)/release/oss-cli $(CONTENTS)/Resources/oss-cli
	cp Config/Info.plist $(CONTENTS)/Info.plist
	cp $(BUILD_DIR)/AppIcon.icns $(CONTENTS)/Resources/AppIcon.icns
	chmod +x $(CONTENTS)/MacOS/OSSDesk $(CONTENTS)/Resources/oss-cli
	codesign --force --deep --sign - $(APP_DIR)

run: app
	$(CONTENTS)/MacOS/OSSDesk

clean:
	swift package clean
	rm -rf dist
