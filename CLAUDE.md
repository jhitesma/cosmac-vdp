# cosmac-vdp

COSMAC VDP: a modern video card for CDP1802 systems. 640 × 480 DVI output,
switchable resolutions (text, tiles, bitmaps), driven through two I/O ports
from a generic 20-pin header. v1 hardware is an RP2350B (Waveshare Core2350B
module); the spec is the contract and hardware conforms to it.

## Commands

- `make test` builds and runs the host tests (test pattern, bring-up wiring
  netlist check, that `bringup/wiring.svg` is current, the reference model's
  unit tests, and the conformance suite). Run it before every commit; CI runs the same thing and
  also builds the firmware.
- `make conformance` re-records `conformance/expected.json` (frame hashes)
  from the model: only after a deliberate spec + model change, and look at the
  PNGs in `build/conformance/` first.
- `make site` builds the browser emulator (`web/` + `model/` + examples) into
  `dist/`; `make serve` serves it on port 8000. Every push to main deploys
  it to https://jhitesma.github.io/cosmac-vdp/ (`.github/workflows/pages.yml`,
  after `make test`). Also a private claude.ai artifact ("COSMAC VDP
  emulator"), republished from `dist/` by hand.
- `make fonts` regenerates `model/fonts.js` from unscii (pinned, hashed).
- `make emma` checks `model/cpu1802.js` step by step against Emma 02's CPU,
  fetched at a pinned commit (network on first run). Run it after any CPU
  change; CI runs it.
- `make fw` builds the RP2350 firmware to `build/fw/cosmac_vdp.uf2` (ARM
  toolchain + `PICO_SDK_PATH`, both in the dev container).
- `make docs` regenerates `bringup/wiring.svg` and `bringup/testpattern.png`.
- `make flash` loads the firmware with picotool (board in BOOTSEL mode and
  visible inside the container; on macOS/Windows copy the .uf2 from the host).
- `make tools` prints toolchain versions.
- Tools found missing mid-session go into the dev container (`.devcontainer/`)
  so they survive rebuilds, not just installed by hand.

## Layout

- `SPEC.md` the contract: header, ports, register map, modes, reset state.
- `bringup/` breadboard bring-up: `wiring.py` netlist (generates
  `wiring.svg`), `BRINGUP.md`, `testpattern.png`.
- `firmware/` Pico SDK project (`PICO_BOARD=waveshare_core2350b`):
  `src/dvi.c` HSTX DVI, `src/pattern.c` test pattern, `test/` host tests.
- `model/` the JavaScript reference model (ES modules, no dependencies):
  `vdp.js` the card (SPEC.md v0.2), `machine.js` an 1802 host with the card
  on ports 2/3, `fonts.js` generated power-on fonts, `cpu1802.js` the CPU,
  `test/` unit tests, `emma/` the Emma 02 comparison
  (`shim.cpp` stubs Emma's GUI; `extract.py` copies its CPU code at build
  time; Emma 02 is never committed, its licence is non-commercial).
- `web/` the emulator page (`index.html`, ES modules from `model/`) and
  interactive demos in `web/examples/`; `tools/mksite.py` assembles `dist/`.
  `model/asm1802.js` is a JS port of `tools/asm1802.py` for the page; a test
  keeps them byte-identical, so change both together.
- `conformance/` 1802 programs that drive the card (`; frames:` and
  `; expect ADDR:` header lines), `expected.json` frame hashes, `run.mjs`.
  The suite every implementation must pass.
- `tools/asm1802.py` two-pass 1802 assembler, copied from cosmac-color-life
  (since extended: `.db "strings"`, I/O ports checked 1-7).
  Short branches must stay in their 256-byte page; the assembler errors if one
  crosses.

## Rules that matter

- The spec leads. A behaviour change goes into `SPEC.md` first, then the
  reference model, then the firmware.
- Hardware facts (pin numbers, data-sheet limits) come from data sheets or
  schematics and are cited; anything unconfirmed is flagged in
  `plans/outstanding-questions.md`. Data sheets are referenced, not committed.
- The RP2350's GPIO are not 5 V tolerant when unpowered: 1802-side signals go
  through 74LVC245 (in) and 74AHCT245 (out).
- HSTX is only on GPIO 12-19; DVI must use those pins.
- Hardware revisions get a tag (`rev-a`, `rev-b`, ...) and a commit message
  that lists what changed and why.

## Working agreement

- At session start, read `pickup-prompt.md` (if present) and scan
  `plans/outstanding-questions.md` for what's open and what's blocking.
- When a question resolves, add a `**Decided/Resolved YYYY-MM-DD:**` line to
  its entry; when a new concern surfaces, add it at the right tier.
- When the user signals end-of-session, invoke the `end-session` skill
  (`.claude/skills/end-session/`) before signing off.
