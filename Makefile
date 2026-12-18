# Builds Ripe.app with the Xcode Command Line Tools alone (xcode-select --install).
#
#   make            build build/Ripe.app
#   make install    copy it to /Applications
#   make cli        link the `ripe` command into $(BINDIR)
#   make test       run the tests
#   make clean

APP      := build/Ripe.app
VERSION  := $(shell cat VERSION)
BINDIR   ?= /usr/local/bin

# Blanket's sounds are fetched from its repository at this release and
# bundled into the app; nothing is downloaded when Ripe runs.
BLANKET_TAG := 0.8.0
BLANKET     := build/blanket-$(BLANKET_TAG)
SOUNDS      := rain storm wind waves stream birds summer-night fireplace coffee-shop city train boat white-noise pink-noise

.PHONY: all app install cli test clean run

all: app

app: $(BLANKET)/.fetched build/AppIcon.icns
	swift build -c release --product Ripe
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources/Sounds \
	  $(APP)/Contents/Resources/i18n
	cp "$$(swift build -c release --show-bin-path)/Ripe" $(APP)/Contents/MacOS/Ripe
	cp Support/Info.plist $(APP)/Contents/Info.plist
	plutil -replace CFBundleShortVersionString -string "$(VERSION)" $(APP)/Contents/Info.plist
	plutil -replace CFBundleVersion -string "$(VERSION)" $(APP)/Contents/Info.plist
	cp build/AppIcon.icns chime.wav $(APP)/Contents/Resources/
	cp i18n/*.json $(APP)/Contents/Resources/i18n/
	for sound in $(SOUNDS); do cp "$(BLANKET)/data/resources/sounds/$$sound.ogg" $(APP)/Contents/Resources/Sounds/; done
	cp $(BLANKET)/SOUNDS_LICENSING.md $(APP)/Contents/Resources/Sounds/
	codesign --force --sign - $(APP)
	@echo "Built $(APP) $(VERSION)"

$(BLANKET)/.fetched:
	rm -rf $(BLANKET)
	git clone --quiet --depth 1 --branch $(BLANKET_TAG) https://github.com/rafaelmardojai/blanket.git $(BLANKET)
	touch $@

build/AppIcon.icns: Support/AppIcon.png
	rm -rf build/AppIcon.iconset
	mkdir -p build/AppIcon.iconset
	for size in 16 32 128 256 512; do \
	  sips -z $$size $$size Support/AppIcon.png --out build/AppIcon.iconset/icon_$${size}x$${size}.png >/dev/null; \
	  sips -z $$((size * 2)) $$((size * 2)) Support/AppIcon.png --out build/AppIcon.iconset/icon_$${size}x$${size}@2x.png >/dev/null; \
	done
	iconutil -c icns build/AppIcon.iconset -o $@

install: app
	osascript -e 'quit app "Ripe"' 2>/dev/null || true
	rm -rf /Applications/Ripe.app
	cp -R $(APP) /Applications/
	open /Applications/Ripe.app
	@echo "Installed /Applications/Ripe.app"

cli:
	mkdir -p $(BINDIR)
	ln -sf /Applications/Ripe.app/Contents/MacOS/Ripe $(BINDIR)/ripe
	@echo "Linked $(BINDIR)/ripe; try: ripe status"

test:
	node tests/strings.test.js
	swift test

run: app
	open $(APP)

clean:
	rm -rf build .build
