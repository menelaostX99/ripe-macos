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

# Blanket's sounds are fetched from its repository at one exact commit (its
# 0.8.0 release) and bundled into the app; nothing is downloaded when Ripe
# runs. Every file is checked against Support/sounds.sha256 on every build.
BLANKET_COMMIT := a961c1faeab69a61605b8733692b709ab5d2f09f
BLANKET        := build/blanket-$(BLANKET_COMMIT)
SOUNDS_OUT     := $(APP)/Contents/Resources/Sounds
SOUNDS      := rain storm wind waves stream birds summer-night fireplace coffee-shop city train boat white-noise pink-noise

.PHONY: all app install cli uninstall-cli test clean run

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
	set -e; for sound in $(SOUNDS); do cp "$(BLANKET)/data/resources/sounds/$$sound.ogg" $(SOUNDS_OUT)/; done
	cp $(BLANKET)/SOUNDS_LICENSING.md $(SOUNDS_OUT)/
	@# What goes into the app is exactly what was reviewed: all fourteen
	@# recordings and their licence list, byte for byte.
	cd $(SOUNDS_OUT) && shasum -a 256 -c "$(CURDIR)/Support/sounds.sha256"
	test "$$(ls $(SOUNDS_OUT) | wc -l | tr -d ' ')" = "$$(wc -l < Support/sounds.sha256 | tr -d ' ')"
	codesign --force --sign - $(APP)
	@echo "Built $(APP) $(VERSION)"

$(BLANKET)/.fetched:
	rm -rf $(BLANKET)
	git init --quiet $(BLANKET)
	git -C $(BLANKET) fetch --quiet --depth 1 https://github.com/rafaelmardojai/blanket.git $(BLANKET_COMMIT)
	git -C $(BLANKET) -c advice.detachedHead=false checkout --quiet FETCH_HEAD
	test "$$(git -C $(BLANKET) rev-parse HEAD)" = "$(BLANKET_COMMIT)"
	touch $@

build/AppIcon.icns: Support/AppIcon.png
	rm -rf build/AppIcon.iconset
	mkdir -p build/AppIcon.iconset
	for size in 16 32 128 256 512; do \
	  sips -z $$size $$size Support/AppIcon.png --out build/AppIcon.iconset/icon_$${size}x$${size}.png >/dev/null; \
	  sips -z $$((size * 2)) $$((size * 2)) Support/AppIcon.png --out build/AppIcon.iconset/icon_$${size}x$${size}@2x.png >/dev/null; \
	done
	iconutil -c icns build/AppIcon.iconset -o $@

# The new app is built and its signature checked before the old one is
# touched, and it is copied in beside the old one before they are swapped.
install: app
	codesign --verify --deep --strict $(APP)
	rm -rf /Applications/Ripe.app.new
	cp -R $(APP) /Applications/Ripe.app.new
	osascript -e 'quit app "Ripe"' 2>/dev/null || true
	rm -rf /Applications/Ripe.app
	mv /Applications/Ripe.app.new /Applications/Ripe.app
	open /Applications/Ripe.app
	@echo "Installed /Applications/Ripe.app"

# The `ripe` command: a link to the app's executable. It is never put over a
# file that is not that link, and uninstall-cli removes only that link.
# BINDIR must be absolute and may contain spaces: make cli BINDIR="$$HOME/My Tools"
export BINDIR
RIPE_EXECUTABLE := /Applications/Ripe.app/Contents/MacOS/Ripe
export RIPE_EXECUTABLE

cli:
	@set -eu; \
	case "$$BINDIR" in /*) ;; *) echo "Use an absolute BINDIR" >&2; exit 2 ;; esac; \
	link="$$BINDIR/ripe"; \
	if [ -L "$$link" ] && [ "$$(readlink "$$link")" = "$$RIPE_EXECUTABLE" ]; then \
	  echo "Already linked at $$link"; \
	elif [ -e "$$link" ] || [ -L "$$link" ]; then \
	  echo "Refusing to replace $$link, which is not Ripe's. Try: make cli BINDIR=\"\$$HOME/bin\"" >&2; exit 1; \
	else \
	  mkdir -p "$$BINDIR"; \
	  ln -s "$$RIPE_EXECUTABLE" "$$link"; \
	  echo "Linked $$link. Turn on the ripe command in Ripe's Settings, then try: ripe status"; \
	fi

uninstall-cli:
	@set -eu; \
	case "$$BINDIR" in /*) ;; *) echo "Use an absolute BINDIR" >&2; exit 2 ;; esac; \
	link="$$BINDIR/ripe"; \
	if [ -L "$$link" ] && [ "$$(readlink "$$link")" = "$$RIPE_EXECUTABLE" ]; then \
	  rm "$$link"; echo "Removed $$link"; \
	else \
	  echo "No Ripe link at $$link. Nothing removed."; \
	fi

test:
	node tests/strings.test.js
	swift test

run: app
	open $(APP)

clean:
	rm -rf build .build
