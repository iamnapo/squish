APP = Squish.app
ARCHS = arm64 x86_64

.PHONY: app install test icon clean

app:
	for arch in $(ARCHS); do swift build -c release --triple $$arch-apple-macosx26.0 || exit 1; done
	rm -rf $(APP) && mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	lipo -create $(foreach arch,$(ARCHS),"$$(swift build -c release --triple $(arch)-apple-macosx26.0 --show-bin-path)/Squish") -output $(APP)/Contents/MacOS/Squish
	cp Info.plist $(APP)/Contents/
	cp Icon.icns $(APP)/Contents/Resources/
	codesign --force --sign - $(APP)

install: app
	mkdir -p ~/Applications && rm -rf ~/Applications/$(APP) && cp -R $(APP) ~/Applications/

test:
	swift test --no-parallel

icon:
	mkdir -p .build
	swiftc -parse-as-library -o .build/icon scripts/icon.swift Sources/Squish/Logo.swift
	.build/icon .build/Icon.iconset && iconutil -c icns .build/Icon.iconset -o Icon.icns

clean:
	rm -rf .build $(APP)
