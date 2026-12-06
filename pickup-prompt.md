I'm picking up the cosmac-vdp project (COSMAC VDP: a modern DVI video
card for CDP1802 systems, RP2350B on a Waveshare Core2350B module).
Before we do anything else, read these files in order:

1. CLAUDE.md — commands, layout and the rules that matter
2. SPEC.md — the card's contract (v0.2, plus §3.4 the program loader,
   now with an optional DMA-loading paragraph)
3. plans/outstanding-questions.md — concerns ranked by severity
   (this session touched Q-02, Q-15, Q-16, Q-18, Q-19)
4. bringup/BUSCARD.md — stage 2, the Elf II bus card

Then summarize:

- Where we left off (2026-12-06, main at the session-wrap commit after
  f985325; make test: pass; make fw: builds). Stage 1 works on hardware: the
  test pattern shows on a monitor (Q-02). Hand-wiring it was hard, so:
  - the through-hole bring-up PCB (bringup/pcb/, Q-18) was designed and
    then PAUSED unrouted (5 connections, DRC errors; still carries the
    old Nano placement);
  - stage 2 will be built on a 41 × 34 stripboard beside the stage 1
    perfboard, joined by loose jumper wires. bringup/bus.html (from
    busguide.py, live on the Pages site) is the step-by-step guide:
    41 perfboard wires to header P (inner ring first), 75 track cuts,
    40 links, the parts, 35 jumpers; it computes cuts/links and checks
    every net. Parts list: bringup/bom-strip.csv (BOM.md). The user is
    about to order parts and build.
- The Arduino Nano is gone everywhere: the RP2350 is the cosmac-loader
  bridge (firmware/src/loader.c + loader_rp.c, second USB CDC port,
  timer-driven wire; host test in make test; verified against the real
  cosmac-load tool over a pty). Not yet tried on hardware. The Elf II
  pulls EF1-EF4 and DMA-IN up itself (RN3, RN1), so no pull-ups on the card.
- DMA loading (Q-19, SPEC §3.4): hardware is in the netlist (GPIO 43 ->
  U5 6A/6Y -> JP9 -> J7 pin 5 -> Elf bus pin 12, one extra harness wire;
  JP9 off for now). The user wants the EF-line loader tested first. Loads
  happen only when armed from the PC, never on a plain RESET/RUN (the Elf
  II has RUN/LOAD switches, no reset button; most resets are restarts).
  Open: whether /DMA-IN asserted at /CLEAR's rising edge is still sampled
  after the init cycle (MPM-201A Fig. 113), the serial command set, and
  making "card resets with the host" firmware policy instead of JP5.
- NEW at the very end (Q-20): the stripboard fits an Elf II slot as an
  edge-finger card, and every signal the card uses is on the even
  contacts. The user is checking which contact the first full strip meets;
  then rework busguide.py's stripboard with the fingers as fixed pins
  (replaces J1, J7 and the DM harness; likely 2 power wires).
- First thing to discuss: anything from the stripboard build (layout
  fit, corner holes assumed 2 × 2, header P position on the perfboard),
  then the EF loader's first hardware test and the bus-monitor firmware
  (BUSCARD.md step 3).

The private claude.ai artifact "VDP bus card wiring" (checklist.html) is
the older single-perfboard plan and still shows the Nano; bus.html
supersedes it. The elf2-card branch is parked (Q-17) and doesn't have this
session's netlist changes (R23/R24 never existed there; JP9/DMA line and
J7's new order would need adding when it resumes).

Don't propose code yet. After your summary, ask me how to proceed.
