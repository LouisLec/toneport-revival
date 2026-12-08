CC = xcrun clang
CFLAGS = -mmacosx-version-min=13.0 -std=c11 -O2 -Wall -Wextra -Werror -Iinclude
OBJCFLAGS = -mmacosx-version-min=13.0 -fobjc-arc -O2 -Wall -Wextra -Werror -Iinclude -Iservice
USBFRAMEWORKS = -framework IOKit -framework CoreFoundation

all: build/ux2-control diagnostics build/toneport-service build/app.stamp build/driver.stamp

diagnostics: build/ux2-probe build/ux2-meters build/ux2-capture

build/ux2-control: tools/ux2-control.m
	mkdir -p build
	$(CC) $(OBJCFLAGS) $< -framework Foundation -o $@

build/ux2-probe: src/probe.c
	mkdir -p build
	$(CC) $(CFLAGS) $< $(USBFRAMEWORKS) -o $@

build/ux2-meters: src/meters.c
	mkdir -p build
	$(CC) $(CFLAGS) $< $(USBFRAMEWORKS) -o $@

build/ux2-capture: src/capture.c
	mkdir -p build
	$(CC) $(CFLAGS) $< $(USBFRAMEWORKS) -o $@

build/engine.o: service/engine.c include/UX2Engine.h include/UX2Shared.h
	mkdir -p build
	$(CC) $(CFLAGS) -c $< -o $@

build/toneport-service: service/main.m service/Settings.m service/Settings.h build/engine.o include/UX2Shared.h
	$(CC) $(OBJCFLAGS) service/main.m service/Settings.m build/engine.o $(USBFRAMEWORKS) -framework Foundation -o $@

build/settings-test: tests/settings.m service/Settings.m service/Settings.h
	mkdir -p build
	$(CC) $(OBJCFLAGS) tests/settings.m service/Settings.m -framework Foundation -o $@

build/shared-test: tests/shared.c include/UX2Shared.h
	mkdir -p build
	$(CC) $(CFLAGS) $< -o $@

build/engine-test: tests/engine_test.c build/engine.o
	$(CC) $(CFLAGS) $< build/engine.o $(USBFRAMEWORKS) -o $@

build/selection-test: tests/selection.m app/UX2Views.m app/UX2Views.h app/Localization.h
	mkdir -p build
	$(CC) $(OBJCFLAGS) tests/selection.m app/UX2Views.m -framework Cocoa -o $@

build/app.stamp: app/main.m app/Localization.h $(wildcard app/Resources/*.lproj/*.strings) app/UX2Views.m app/UX2Views.h app/icon.m app/Assets/ux2-front.png app/Assets/ux2-rear.png app/Info.plist app/build.sh
	sh app/build.sh
	touch $@

build/driver.stamp: driver/UX2HAL.c driver/Info.plist driver/build.sh include/UX2Shared.h tests/haltest.c tests/hal_factory.c
	sh driver/build.sh
	touch $@

check: all build/settings-test build/shared-test build/engine-test build/selection-test
	./build/ux2-meters --self-test
	./build/ux2-capture --self-test
	./build/settings-test
	./build/selection-test
	python3 tools/check-localization.py
	./build/ux2-control --self-test
	./build/shared-test
	./build/engine-test
	./build/haltest
	./build/hal-factory-test build/TonePortRevival.driver/Contents/MacOS/TonePortRevival

release-check: check
	codesign --force --sign - build/toneport-service
	codesign --force --sign - "build/TonePort Revival.app"
	codesign --force --sign - build/TonePortRevival.driver
	codesign --verify --strict "build/TonePort Revival.app"
	codesign --verify --strict build/TonePortRevival.driver
	plutil -lint packaging/io.toneport.revival.service.plist
	sh -n packaging/build.sh packaging/scripts/preinstall packaging/scripts/postinstall packaging/uninstall.sh

package:
	sh packaging/build.sh

.PHONY: all diagnostics check release-check package
