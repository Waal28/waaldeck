.PHONY: build run test-unit verify package install benchmark clean

build:
	swift build --package-path native -c release --product WaalDeck

run:
	swift run --package-path native WaalDeck

test-unit:
	swift run --package-path native WaalDeckVerify --unit

verify:
	swift run --package-path native WaalDeckVerify

package:
	bash native/scripts/package-mac.sh

install:
	bash native/scripts/package-mac.sh --install

benchmark:
	bash native/scripts/benchmark-ram.sh

clean:
	rm -rf native/.build native/dist
