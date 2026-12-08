# Do not mind me. I'm just a nice wrapper around xcodebuild(1).

XCB           = xcodebuild
XCPIPE        =
CONFIGURATION = Debug
SCHEME        = PandaM
PANDAM        = ./build/$(CONFIGURATION)/PandaM.app/Contents/MacOS/PandaM
DEBUGGER      = lldb

# For some reason the project's SYMROOT setting is ignored when we specify an
# explicit -project option. The -project option is required when using xctool.
COMMON_OPTS   = -project PandaM.xcodeproj SYMROOT=build

all: pandam

pandam:
	$(XCB) $(COMMON_OPTS) -configuration $(CONFIGURATION) -scheme $(SCHEME) $(XCPIPE)

run: pandam
	$(PANDAM)

dbg: pandam
	$(DEBUGGER) $(PANDAM)

install:
	$(XCB) $(COMMON_OPTS) -configuration Release -scheme PandaM
	rm -rf /Applications/PandaM.app
	cp -a ./build/Release/PandaM.app /Applications/

clean:
	$(XCB) $(COMMON_OPTS) -scheme $(SCHEME) clean
	rm -rf build

.PHONY: all pandam run dbg clean install
