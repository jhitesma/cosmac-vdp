# cosmac-vdp: a modern video card for CDP1802 systems.
#
#   make test    host tests: test pattern, bring-up wiring check, reference
#                model unit tests, conformance suite (CI runs this)
#   make conformance   re-record conformance/expected.json from the model
#                (after a deliberate change to the spec and model)
#   make fw      RP2350 firmware -> build/fw/cosmac_vdp.uf2 (needs the ARM
#                toolchain and PICO_SDK_PATH; both are in the dev container)
#   make docs    regenerate bringup/wiring.svg, buscard.svg, checklist.html,
#                hdmi.html, bus.html, bustest.html, bom-tht.csv, bom-strip.csv, pcb/bom.csv and testpattern.png
#   make bringup-pcb   DRC, renders and Gerbers of the bring-up board
#                (bringup/pcb/; KiCad in the dev container)
#   make all     test + fw
#   make tools   print toolchain versions
#   make flash   load build/fw/cosmac_vdp.uf2 with picotool (board in BOOTSEL
#                mode and visible to this machine)
#   make demo    the OUT 2 demos as Intel HEX for cosmac-loader: build/out2.hex
#                (Elf II, 32K), build/out2-pe.hex and build/out2-pe-copper.hex
#                (PE Elf, 256 bytes)
#   make site    build the browser emulator into dist/ (make serve: on port 8000)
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

# SingleStepTests/cdp1802 (MIT): 5,000 hardware-verified tests per opcode (make sst).
SST_COMMIT := e2268ebd5802b8213ffbface2a6c995cfa489895
SST := $(BUILD)/sst

# unscii 2.1 (github.com/viznut/unscii), public domain: the power-on fonts.
UNSCII_COMMIT := 257b4dfeb50651510fe8b9cf4f151a148a4490e4
UNSCII8_SHA256 := 03094f7fbab7085cf6a6b624cee61e47e71ce5d0c2f308c2f4436afdc17f776c
UNSCII16_SHA256 := 2642c8b748fa81f24d76772d70c55faa720d98fadfec8133daf89136c5c8bfb1
UNSCII := $(BUILD)/unscii

.PHONY: all test fw docs tools flash clean emma sst fonts conformance site serve demo bringup-pcb bench-app
all: test fw

test:
	mkdir -p $(BUILD)
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $(BUILD)/pattern_test \
	  firmware/test/pattern_test.c firmware/src/pattern.c
	$(BUILD)/pattern_test $(BUILD)/testpattern.ppm
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $(BUILD)/loader_test \
	  firmware/test/loader_test.c firmware/src/loader.c
	$(BUILD)/loader_test
	node firmware/test/qterm_edges.mjs $(BUILD)/qterm_edges.txt
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $(BUILD)/qterm_test \
	  firmware/test/qterm_test.c firmware/src/qterm.c
	$(BUILD)/qterm_test $(BUILD)/qterm_edges.txt
	node firmware/test/qterm_edges.mjs $(BUILD)/tek_edges.txt web/examples/tekdemo.asm 8
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -DVDP_HOST -o $(BUILD)/tek_test firmware/test/tek_test.c \
	  firmware/src/tek.c firmware/src/qterm.c firmware/src/vdp_core.c firmware/src/vdp_render.c
	$(BUILD)/tek_test $(BUILD)/tek_edges.txt $(BUILD)/tek.ppm
	node firmware/test/q_model_frame.mjs web/examples/tekdemo.asm 8 $(BUILD)/tek_model.ppm >/dev/null
	@cmp -s $(BUILD)/tek_model.ppm $(BUILD)/tek.ppm \
	  && echo "ok   tek 4014: the model (model/qterm.js) draws the firmware's frame, byte for byte" \
	  || { echo "FAIL tek 4014: model/qterm.js and tek.c draw different frames"; exit 1; }
	node firmware/test/qterm_edges.mjs $(BUILD)/regisdemo_edges.txt web/examples/regisdemo.asm 3.2
	mkdir -p $(BUILD)/regis_m $(BUILD)/regis_c
	node firmware/test/regis_fuzz.mjs $(BUILD)/regis_in 100
	cp firmware/test/regis/*.rgs $(BUILD)/regis_in/
	node firmware/test/regis_frames.mjs $(BUILD)/regis_m $(BUILD)/regis_in
	node firmware/test/q_model_frame.mjs web/examples/regisdemo.asm 3.2 $(BUILD)/regis_m/regisdemo.ppm >/dev/null
	node firmware/test/qterm_edges.mjs $(BUILD)/regisscene_edges.txt web/examples/regisscene.asm 54.6
	node firmware/test/q_model_frame.mjs web/examples/regisscene.asm 54.6 $(BUILD)/regis_m/regisscene.ppm \
	  $(BUILD)/regisscene_edges.txt >/dev/null
	node firmware/test/qterm_edges.mjs $(BUILD)/tekscene_edges.txt web/examples/tekscene.asm 58
	node firmware/test/q_model_frame.mjs web/examples/tekscene.asm 58 $(BUILD)/regis_m/tekscene.ppm \
	  $(BUILD)/tekscene_edges.txt >/dev/null
	node firmware/test/qterm_edges.mjs $(BUILD)/life5_edges.txt web/examples/life5.asm 40
	node firmware/test/q_model_frame.mjs web/examples/life5.asm 40 $(BUILD)/regis_m/life5.ppm \
	  $(BUILD)/life5_edges.txt >/dev/null
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -DVDP_HOST -o $(BUILD)/regis_test firmware/test/regis_test.c \
	  firmware/src/regis.c firmware/src/screen.c firmware/src/tek.c firmware/src/term.c firmware/src/qterm.c \
	  firmware/src/vdp_core.c firmware/src/vdp_render.c -lm
	$(BUILD)/regis_test $(BUILD)/regis_c $(BUILD)/regisdemo_edges.txt,$(BUILD)/regisscene_edges.txt,$(BUILD)/tekscene_edges.txt,$(BUILD)/life5_edges.txt \
	  $(BUILD)/regis_in/*.rgs
	@n=0; for f in $(BUILD)/regis_m/*.ppm; do n=$$((n+1)); cmp -s $$f $(BUILD)/regis_c/$$(basename $$f) \
	  || { echo "FAIL regis: model/regis.js and regis.c draw $$(basename $$f .ppm) differently"; exit 1; }; done; \
	  echo "ok   regis: the model and regis.c draw all $$n frames identically (scripts, 100 random, regisdemo, regisscene, tekscene, life5)"
	$(PY) tools/asm1802.py web/examples/qterm.asm $(BUILD)/qterm.hex >/dev/null
	$(PY) tools/asm1802.py web/examples/tekdemo.asm $(BUILD)/tekdemo.hex >/dev/null
	$(PY) firmware/test/dmaload_test.py $(BUILD)/qterm.hex
	$(PY) tools/mkfontc.py --check
	node firmware/test/vdp_trace.mjs $(BUILD)/vdp
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -DVDP_HOST -o $(BUILD)/vdp_test \
	  firmware/test/vdp_test.c firmware/src/vdp_core.c firmware/src/vdp_render.c firmware/src/bus_core.c
	$(BUILD)/vdp_test $(BUILD)/vdp
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -DVDP_HOST -o $(BUILD)/vdp_render_test \
	  firmware/test/vdp_render_test.c firmware/src/vdp_core.c firmware/src/vdp_render.c
	$(BUILD)/vdp_render_test
	$(CC) -std=c11 -Wall -Wextra -Werror -O2 -o $(BUILD)/vdp_blit_test \
	  firmware/test/vdp_blit_test.c firmware/src/vdp_core.c
	$(BUILD)/vdp_blit_test
	$(PY) firmware/test/vdp_frames.py $(BUILD)/vdp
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
	$(PY) bringup/hdmiguide.py $(BUILD)/hdmi.html
	@cmp -s $(BUILD)/hdmi.html bringup/hdmi.html \
	  && echo "ok   bringup/hdmi.html is up to date" \
	  || { echo "FAIL bringup/hdmi.html is stale: run make docs"; exit 1; }
	$(PY) bringup/busguide.py $(BUILD)/bus.html
	@cmp -s $(BUILD)/bus.html bringup/bus.html \
	  && echo "ok   bringup/bus.html is up to date" \
	  || { echo "FAIL bringup/bus.html is stale: run make docs"; exit 1; }
	$(PY) bringup/bustest.py $(BUILD)/bustest.html
	@cmp -s $(BUILD)/bustest.html bringup/bustest.html \
	  && echo "ok   bringup/bustest.html is up to date" \
	  || { echo "FAIL bringup/bustest.html is stale: run make docs"; exit 1; }
	$(PY) bringup/bom.py $(BUILD)/bom
	@cmp -s $(BUILD)/bom/bom-tht.csv bringup/bom-tht.csv \
	  && echo "ok   bringup/bom-tht.csv is up to date" \
	  || { echo "FAIL bringup/bom-tht.csv is stale: run make docs"; exit 1; }
	@cmp -s $(BUILD)/bom/bom-strip.csv bringup/bom-strip.csv \
	  && echo "ok   bringup/bom-strip.csv is up to date" \
	  || { echo "FAIL bringup/bom-strip.csv is stale: run make docs"; exit 1; }
	@cmp -s $(BUILD)/bom/pcb/bom.csv bringup/pcb/bom.csv \
	  && echo "ok   bringup/pcb/bom.csv is up to date" \
	  || { echo "FAIL bringup/pcb/bom.csv is stale: run make docs"; exit 1; }
	$(PY) bringup/pcb/netlist.py
	$(NODE) --test --test-reporter=dot model/test/
	$(NODE) conformance/run.mjs $(BUILD)/conformance
	$(PY) tools/mksite.py $(BUILD)/site

emma: $(EMMA)/emma1802
	$(PY) tools/asm1802.py model/emma/progs/interrupt.asm $(EMMA)/interrupt.json
	$(NODE) model/emma/compare.mjs $(EMMA)/emma1802 $(EMMA)/work 1000 4000 $(EMMA)/interrupt.json

sst: $(SST)/repo/v2
	$(NODE) model/sst/run.mjs $(SST)/repo/v2

$(SST)/repo/v2:
	rm -rf $(SST)/repo && mkdir -p $(SST)/repo
	git -C $(SST)/repo init -q
	git -C $(SST)/repo fetch -q --depth 1 https://github.com/SingleStepTests/cdp1802.git $(SST_COMMIT)
	git -C $(SST)/repo checkout -q FETCH_HEAD

conformance:
	$(NODE) conformance/run.mjs --update $(BUILD)/conformance

demo:
	mkdir -p $(BUILD)
	$(PY) tools/asm1802.py web/examples/out2.asm $(BUILD)/out2.hex
	sed 's/^BALLSONLY = 0 /BALLSONLY = 1 /' web/examples/out2.asm > $(BUILD)/out2-balls.asm
	$(PY) tools/asm1802.py $(BUILD)/out2-balls.asm $(BUILD)/out2-balls.hex
	$(PY) tools/asm1802.py web/examples/out2-pe.asm $(BUILD)/out2-pe.hex
	$(PY) tools/asm1802.py web/examples/out2-pe-copper.asm $(BUILD)/out2-pe-copper.hex
	$(PY) tools/asm1802.py web/examples/qterm.asm $(BUILD)/qterm.hex
	$(PY) tools/asm1802.py web/examples/tekdemo.asm $(BUILD)/tekdemo.hex
	$(PY) tools/asm1802.py web/examples/regisdemo.asm $(BUILD)/regisdemo.hex
	$(PY) tools/asm1802.py web/examples/regisscene.asm $(BUILD)/regisscene.hex
	$(PY) tools/asm1802.py web/examples/tekscene.asm $(BUILD)/tekscene.hex
	$(PY) tools/asm1802.py web/examples/life5.asm $(BUILD)/life5.hex
	$(PY) tools/asm1802.py web/examples/life4.asm $(BUILD)/life4.hex
	$(PY) tools/asm1802.py web/examples/snake.asm $(BUILD)/snake.hex
	$(PY) tools/asm1802.py web/examples/gems.asm $(BUILD)/gems.hex
	$(PY) tools/asm1802.py web/examples/lander.asm $(BUILD)/lander.hex
	$(PY) tools/asm1802.py web/examples/artillery.asm $(BUILD)/artillery.hex
	$(PY) tools/asm1802.py web/examples/vaults.asm $(BUILD)/vaults.hex
	$(PY) tools/asm1802.py web/examples/fractal.asm $(BUILD)/fractal.hex
	$(PY) tools/asm1802.py bringup/hwtest/vdatatest.asm $(BUILD)/vdatatest.hex
	$(PY) tools/asm1802.py bringup/hwtest/irqshow.asm $(BUILD)/irqshow.hex
	$(PY) tools/asm1802.py bringup/hwtest/busworst.asm $(BUILD)/busworst.hex
	$(PY) tools/asm1802.py bringup/hwtest/keytest.asm $(BUILD)/keytest.hex
	$(PY) bringup/hwtest/dmacheck.py $(BUILD)/dmacheck.hex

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
	@ls -l $(BUILD)/fw/cosmac_vdp.uf2 $(BUILD)/fw/cosmac_vdp_txb.uf2

docs: test
	cp $(BUILD)/wiring.svg bringup/wiring.svg
	cp $(BUILD)/buscard.svg bringup/buscard.svg
	cp $(BUILD)/checklist.html bringup/checklist.html
	cp $(BUILD)/hdmi.html bringup/hdmi.html
	cp $(BUILD)/bus.html bringup/bus.html
	cp $(BUILD)/bustest.html bringup/bustest.html
	cp $(BUILD)/bom/bom-tht.csv bringup/
	cp $(BUILD)/bom/bom-strip.csv bringup/
	cp $(BUILD)/bom/pcb/bom.csv bringup/pcb/
	$(PY) -c "from PIL import Image; Image.open('$(BUILD)/testpattern.ppm').save('bringup/testpattern.png')"

# the bench app (tools/vdp-bench): build/vdp-bench.exe for Windows and
# build/vdp-bench for Linux (macOS: build it there with cargo, or in CI)
BENCH_TARGET = $(BUILD)/vdp-bench-target
bench-app:
	cd tools/vdp-bench && CARGO_TARGET_DIR=$(abspath $(BENCH_TARGET)) cargo test --release
	cd tools/vdp-bench && CARGO_TARGET_DIR=$(abspath $(BENCH_TARGET)) cargo build --release
	cd tools/vdp-bench && CARGO_TARGET_DIR=$(abspath $(BENCH_TARGET)) cargo build --release --target x86_64-pc-windows-gnu
	cp $(BENCH_TARGET)/release/vdp-bench $(BUILD)/vdp-bench
	cp $(BENCH_TARGET)/x86_64-pc-windows-gnu/release/vdp-bench.exe $(BUILD)/vdp-bench.exe
	@ls -l $(BUILD)/vdp-bench $(BUILD)/vdp-bench.exe

bringup-pcb:
	bringup/pcb/fab.sh $(BUILD)/bringup-pcb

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
