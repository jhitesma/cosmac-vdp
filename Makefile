# cosmac-vdp: a modern video card for CDP1802 systems.
#
#   make test    host tests: test pattern, bring-up wiring check, reference
#                model unit tests (CI runs this)
#   make fw      RP2350 firmware -> build/fw/cosmac_vdp.uf2 (needs the ARM
#                toolchain and PICO_SDK_PATH; both are in the dev container)
#   make docs    regenerate bringup/wiring.svg and bringup/testpattern.png
#   make all     test + fw
#   make tools   print toolchain versions
#   make flash   load build/fw/cosmac_vdp.uf2 with picotool (board in BOOTSEL
#                mode and visible to this machine)
#   make emma    check model/cpu1802.js against Emma 02's CPU, fetched at a
#                pinned commit (network on first run; CI runs this)

PY ?= python3
CC ?= cc
CXX ?= c++
NODE ?= node
BUILD := build

# Emma 02 (github.com/etxmato/emma_02), the reference 1802 for the model. Its licence
# allows non-commercial use only, so it is fetched at build time, never committed.
EMMA_COMMIT := 9bd1cdb1fd020081d6536a94d19351c94578acd0
EMMA_SHA256 := 4b8e8bbbbdcd2fa8b19a66df057222d17ae6a777eba4af16ed3f37fc64e2a7e5
EMMA := $(BUILD)/emma

.PHONY: all test fw docs tools flash clean emma
all: test fw

test:
	mkdir -p $(BUILD)
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $(BUILD)/pattern_test \
	  firmware/test/pattern_test.c firmware/src/pattern.c
	$(BUILD)/pattern_test $(BUILD)/testpattern.ppm
	$(PY) bringup/wiring.py $(BUILD)/wiring.svg
	@cmp -s $(BUILD)/wiring.svg bringup/wiring.svg \
	  && echo "ok   bringup/wiring.svg is up to date" \
	  || { echo "FAIL bringup/wiring.svg is stale: run make docs"; exit 1; }
	$(NODE) --test --test-reporter=dot model/test/

emma: $(EMMA)/emma1802
	$(PY) tools/asm1802.py model/emma/progs/interrupt.asm $(EMMA)/interrupt.json
	$(NODE) model/emma/compare.mjs $(EMMA)/emma1802 $(EMMA)/work 1000 4000 $(EMMA)/interrupt.json

$(EMMA)/cdp1802.cpp:
	mkdir -p $(EMMA)
	curl -sSfL -o $@.tmp https://raw.githubusercontent.com/etxmato/emma_02/$(EMMA_COMMIT)/src/cdp1802.cpp
	echo "$(EMMA_SHA256)  $@.tmp" | sha256sum -c --quiet
	mv $@.tmp $@

$(EMMA)/emma1802: model/emma/shim.cpp model/emma/extract.py $(EMMA)/cdp1802.cpp
	$(PY) model/emma/extract.py $(EMMA)/cdp1802.cpp $(EMMA)/emma1802.inc
	$(CXX) -std=c++17 -O2 -w -I$(EMMA) -o $@ model/emma/shim.cpp

fw:
	cmake -S firmware -B $(BUILD)/fw -G Ninja
	ninja -C $(BUILD)/fw
	@ls -l $(BUILD)/fw/cosmac_vdp.uf2

docs: test
	cp $(BUILD)/wiring.svg bringup/wiring.svg
	$(PY) -c "from PIL import Image; Image.open('$(BUILD)/testpattern.ppm').save('bringup/testpattern.png')"

flash: fw
	picotool load -x $(BUILD)/fw/cosmac_vdp.uf2

tools:
	@echo "cc:          $$($(CC) --version 2>/dev/null | head -n1)"
	@echo "python:      $$($(PY) --version 2>&1)"
	@echo "node:        $$(node --version 2>/dev/null || echo 'not installed')"
	@echo "arm-gcc:     $$(arm-none-eabi-gcc --version 2>/dev/null | head -n1 || echo 'not installed')"
	@echo "cmake:       $$(cmake --version 2>/dev/null | head -n1 || echo 'not installed')"
	@echo "ninja:       $$(ninja --version 2>/dev/null || echo 'not installed')"
	@echo "pico-sdk:    $${PICO_SDK_PATH:-not set}"
	@echo "picotool:    $$(picotool version 2>/dev/null | head -n1 || echo 'not installed')"
	@echo "openocd:     $$(openocd --version 2>&1 | head -n1 || echo 'not installed')"
	@echo "gdb:         $$(gdb-multiarch --version 2>/dev/null | head -n1 || echo 'not installed')"
	@echo "kicad-cli:   $$(kicad-cli version 2>/dev/null || echo 'not installed')"
	@echo "freerouting: $$(command -v freerouting >/dev/null && echo installed || echo 'not installed')"
	@echo "playwright:  $$(playwright --version 2>/dev/null || echo 'not installed')"
	@echo "claude:      $$(claude --version 2>/dev/null || echo 'not installed')"

clean:
	rm -rf $(BUILD)
