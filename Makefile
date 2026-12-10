# Command Line Tools ship Swift Testing outside the default search paths.
FW := $(shell xcode-select -p)/Library/Developer/Frameworks
TESTFLAGS := -Xswiftc -F -Xswiftc $(FW) -Xlinker -F -Xlinker $(FW) -Xlinker -rpath -Xlinker $(FW) \
	-Xlinker -rpath -Xlinker $(FW)/../usr/lib \
	-Xswiftc -plugin-path -Xswiftc $(shell xcode-select -p)/usr/lib/swift/host/plugins/testing

.PHONY: build run test check app install uninstall
build:
	swift build -c release
run:
	swift run -c release beacon
test:
	swift test $(TESTFLAGS)
check:
	swift run beacon --check
app:
	scripts/bundle.sh
install:
	scripts/install.sh
uninstall:
	-pkill -x beacon
	rm -rf "$(HOME)/Applications/Beacon.app"
