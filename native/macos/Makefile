CC = xcrun clang
CFLAGS += -fobjc-arc -Wall -Wextra -Werror -O2 -mmacosx-version-min=14.0
LDLIBS = -framework AppKit -framework ApplicationServices
CORE = Desktop.m Gate.m
HEADERS = Desktop.h Gate.h
PREFIX ?= /usr/local

all: build/gxde-computer-use-macos

build:
	mkdir -p $@

build/gxde-computer-use-macos: $(CORE) $(HEADERS) Local.m | build
	$(CC) $(CFLAGS) $(CORE) Local.m $(LDLIBS) -o $@

install: all
	install -d "$(DESTDIR)$(PREFIX)/bin"
	install build/gxde-computer-use-macos "$(DESTDIR)$(PREFIX)/bin/"

# Only the test owner can launch the dedicated synthetic app; no permission switch in the product.
build/owned: $(CORE) $(HEADERS) tests/Owner.m | build
	$(CC) $(CFLAGS) -I. $(CORE) tests/Owner.m $(LDLIBS) -o $@

build/Sample.app/Contents/MacOS/Sample: tests/Sample.m tests/Info.plist | build
	mkdir -p build/Sample.app/Contents/MacOS
	cp tests/Info.plist build/Sample.app/Contents/
	$(CC) $(CFLAGS) tests/Sample.m $(LDLIBS) -o $@

check: all build/owned build/Sample.app/Contents/MacOS/Sample
	node tests/real.mjs

.PHONY: all install check
