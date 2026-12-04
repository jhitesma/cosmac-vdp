# cosmac-vdp: a modern video card for CDP1802 systems.
#
#   make test    host tests: test pattern, bring-up wiring check, reference
#                model unit tests, conformance suite (CI runs this)
#   make conformance   re-record conformance/expected.json from the model
#                (after a deliberate change to the spec and model)
#   make fw      RP2350 firmware -> build/fw/cosmac_vdp.uf2 (needs the ARM
#                toolchain and PICO_SDK_PATH; both are in the dev container)
#   make docs    regenerate bringup/wiring.svg, buscard.svg, checklist.html,
#                the BOMs (bom-tht.csv, bom-pcb.csv) and testpattern.png
#   make all     test + fw
#   make tools   print toolchain versions
#   make flash   load build/fw/cosmac_vdp.uf2 with picotool (board in BOOTSEL
#                mode and visible to this machine)
#   make demo    the OUT 2 demos as Intel HEX for cosmac-loader: build/out2.hex
#                (Elf II, 32K), build/out2-pe.hex and build/out2-pe-copper.hex
#                (PE Elf, 256 bytes)
#   make site    build the browser emulator into dist/ (make serve: on port 8000)
#   make pcb     regenerate the AVI Elf II card's schematic from pcb/elf2/card.py,
#                then KiCad ERC, netlist check and DRC (dev container)
#   make fonts   regenerate model/fonts.js from unscii (network)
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

# Raspberry Pi's RP2350B minimal design R4-S1 (MIT): pcb/elf2/board.py copies
# its RP2350B core layout. Fetched at build time.
RP2350_REF_URL := https://pip.raspberrypi.com/documents/RP-010329-CA
RP2350_REF_SHA256 := 586c6e0d55452cdda6354ffde964e9c3b11a9f91eb903f5b5f67e47788af3baa
RP2350_REF := $(BUILD)/rp2350-ref/RPI-RP2350B-MINIMAL_R4-S1_public/RPI-RP2350B-MINIMAL_R4-S1.kicad_pcb

# unscii 2.1 (github.com/viznut/unscii), public domain: the power-on fonts.
UNSCII_COMMIT := 257b4dfeb50651510fe8b9cf4f151a148a4490e4
UNSCII8_SHA256 := 03094f7fbab7085cf6a6b624cee61e47e71ce5d0c2f308c2f4436afdc17f776c
UNSCII16_SHA256 := 2642c8b748fa81f24d76772d70c55faa720d98fadfec8133daf89136c5c8bfb1
UNSCII := $(BUILD)/unscii

.PHONY: all test fw docs tools flash clean emma fonts conformance site serve demo pcb pcb-new pcb-route pcb-export pcb-export-unplaced pcb-export-placed pcb-fab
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
	$(PY) bringup/buscard.py $(BUILD)/buscard.svg
	@cmp -s $(BUILD)/buscard.svg bringup/buscard.svg \
	  && echo "ok   bringup/buscard.svg is up to date" \
	  || { echo "FAIL bringup/buscard.svg is stale: run make docs"; exit 1; }
	$(PY) bringup/checklist.py $(BUILD)/checklist.html
	@cmp -s $(BUILD)/checklist.html bringup/checklist.html \
	  && echo "ok   bringup/checklist.html is up to date" \
	  || { echo "FAIL bringup/checklist.html is stale: run make docs"; exit 1; }
	$(PY) bringup/bom.py $(BUILD)/bom
	@for f in bom-tht.csv bom-pcb.csv; do cmp -s $(BUILD)/bom/$$f bringup/$$f \
	  && echo "ok   bringup/$$f is up to date" \
	  || { echo "FAIL bringup/$$f is stale: run make docs"; exit 1; }; done
	@if [ -d /usr/share/kicad/symbols ]; then $(PY) pcb/elf2/card.py --check; \
	  else echo "skip pcb/elf2: KiCad's libraries aren't installed (the dev container has them)"; fi
	$(NODE) --test --test-reporter=dot model/test/
	$(NODE) conformance/run.mjs $(BUILD)/conformance
	$(PY) tools/mksite.py $(BUILD)/site

emma: $(EMMA)/emma1802
	$(PY) tools/asm1802.py model/emma/progs/interrupt.asm $(EMMA)/interrupt.json
	$(NODE) model/emma/compare.mjs $(EMMA)/emma1802 $(EMMA)/work 1000 4000 $(EMMA)/interrupt.json

conformance:
	$(NODE) conformance/run.mjs --update $(BUILD)/conformance

demo:
	mkdir -p $(BUILD)
	$(PY) tools/asm1802.py web/examples/out2.asm $(BUILD)/out2.hex
	$(PY) tools/asm1802.py web/examples/out2-pe.asm $(BUILD)/out2-pe.hex
	$(PY) tools/asm1802.py web/examples/out2-pe-copper.asm $(BUILD)/out2-pe-copper.hex

site:
	$(PY) tools/mksite.py dist

serve: site
	$(PY) -m http.server -d dist 8000

fonts: $(UNSCII)/unscii-8.hex $(UNSCII)/unscii-16.hex
	$(PY) tools/mkfont.py $^ model/fonts.js

$(UNSCII)/unscii-8.hex $(UNSCII)/unscii-16.hex:
	mkdir -p $(UNSCII)
	curl -sSfL -o $@.tmp https://raw.githubusercontent.com/viznut/unscii/$(UNSCII_COMMIT)/fontfiles/$(notdir $@)
	echo "$(if $(findstring 16,$(notdir $@)),$(UNSCII16_SHA256),$(UNSCII8_SHA256))  $@.tmp" | sha256sum -c --quiet
	mv $@.tmp $@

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
	cp $(BUILD)/buscard.svg bringup/buscard.svg
	cp $(BUILD)/checklist.html bringup/checklist.html
	cp $(BUILD)/bom/bom-tht.csv $(BUILD)/bom/bom-pcb.csv bringup/
	$(PY) -c "from PIL import Image; Image.open('$(BUILD)/testpattern.ppm').save('bringup/testpattern.png')"

pcb:
	$(PY) pcb/elf2/card.py --kicad $(BUILD)/elf2
	$(PY) pcb/drc.py pcb/elf2/cosmac-vdp-elf2.kicad_pcb $(BUILD)/elf2/drc.json

# Start the Elf II board over from card.py (overwrites the layout!)
pcb-new: $(RP2350_REF)
	RP2350_REF=$(RP2350_REF) $(PY) pcb/elf2/board.py --force

# Autoroute the Elf II board with Freerouting, then GND stitching (saves in place)
pcb-route:
	$(PY) pcb/elf2/route.py 50
	$(PY) pcb/drc.py pcb/elf2/cosmac-vdp-elf2.kicad_pcb $(BUILD)/elf2/drc.json

# The Elf II project, unrouted, with fixed parts locked: an upload for an
# outside router (Quilter, DeepPCB). Leaves the committed board alone.
# JLCPCB files from a board (default the Elf II card): Gerbers, drill, BOM, CPL
FAB_PCB ?= pcb/elf2/cosmac-vdp-elf2.kicad_pcb
pcb-fab:
	$(PY) pcb/fab.py $(FAB_PCB) bringup/bom-pcb.csv $(BUILD)/elf2-fab
	$(PY) pcb/fab.py $(FAB_PCB) bringup/bom-pcb.csv $(BUILD)/elf2-fab-partial --partial
	$(PY) pcb/fab.py $(FAB_PCB) bringup/bom-pcb.csv $(BUILD)/elf2-fab-smd --smd

pcb-export: $(RP2350_REF)
	rm -rf $(BUILD)/elf2-export && mkdir -p $(BUILD)/elf2-export
	cp -r pcb/elf2/cosmac-vdp-elf2.kicad_pro pcb/elf2/cosmac-vdp-elf2.kicad_sch pcb/elf2/cosmac_vdp.kicad_sym \
	  pcb/elf2/cosmac_vdp.pretty pcb/elf2/sym-lib-table pcb/elf2/fp-lib-table $(BUILD)/elf2-export/
	RP2350_REF=$(RP2350_REF) $(PY) pcb/elf2/board.py --force --out $(BUILD)/elf2-export/cosmac-vdp-elf2.kicad_pcb
	cd $(BUILD) && rm -f cosmac-vdp-elf2-unrouted.zip && zip -qr cosmac-vdp-elf2-unrouted.zip elf2-export
	@echo "upload $(BUILD)/cosmac-vdp-elf2-unrouted.zip"

# The same, with every unlocked part parked off the board for the router to place
pcb-export-unplaced: $(RP2350_REF)
	rm -rf $(BUILD)/elf2-export-unplaced && mkdir -p $(BUILD)/elf2-export-unplaced
	cp pcb/elf2/cosmac-vdp-elf2.kicad_pro pcb/elf2/cosmac-vdp-elf2.kicad_sch $(BUILD)/elf2-export-unplaced/
	RP2350_REF=$(RP2350_REF) $(PY) pcb/elf2/board.py --force --unplace --out $(BUILD)/elf2-export-unplaced/cosmac-vdp-elf2.kicad_pcb

# The same, placed as another board (a placer's run), every part on the top, for routing only
pcb-export-placed: $(RP2350_REF)
	test -n "$(PLACE_FROM)" || (echo "usage: make pcb-export-placed PLACE_FROM=board.kicad_pcb"; exit 1)
	rm -rf $(BUILD)/elf2-export-placed && mkdir -p $(BUILD)/elf2-export-placed
	cp pcb/elf2/cosmac-vdp-elf2.kicad_pro pcb/elf2/cosmac-vdp-elf2.kicad_sch $(BUILD)/elf2-export-placed/
	RP2350_REF=$(RP2350_REF) $(PY) pcb/elf2/board.py --force --place-from $(PLACE_FROM) --out $(BUILD)/elf2-export-placed/cosmac-vdp-elf2.kicad_pcb
	$(PY) pcb/drc.py $(BUILD)/elf2-export-placed/cosmac-vdp-elf2.kicad_pcb $(BUILD)/elf2-export-placed/drc.json
	rm $(BUILD)/elf2-export-placed/drc.json

$(RP2350_REF):
	mkdir -p $(BUILD)/rp2350-ref
	curl -sSfL -o $(BUILD)/rp2350-ref/ref.zip $(RP2350_REF_URL)
	echo "$(RP2350_REF_SHA256)  $(BUILD)/rp2350-ref/ref.zip" | sha256sum -c --quiet
	cd $(BUILD)/rp2350-ref && unzip -oq ref.zip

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
