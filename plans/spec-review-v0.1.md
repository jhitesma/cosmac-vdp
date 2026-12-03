# SPEC v0.1 review (Q-05)

Written 2026-12-03 while starting `model/vdp.js`. Each item is a place where
SPEC.md v0.1 leaves the reference model (and so every implementation) to guess.
Each has a recommendation; once decided, the answers go into SPEC.md (v0.2),
then the model, then the firmware.

**Status: decided 2026-12-03 (user), in SPEC.md v0.2.** The user accepted
every recommendation and chose unscii for the fonts (C3), with a font of the
project's own possibly later. B2 was left open ("not sure"; the card serves
slow high-resolution drawing and very low resolution action, 64 × 32 or
less); it was decided as **full wrap with a new `ROWS` register** (L+E/L+F),
not the H-wrap/V-linear first recommended: on a slow 1802 the text console
is where hardware scrolling pays, and wrap makes a console scroll one row
cleared plus a `SCROLL_Y` change, with no map copying. C1's palette values
were checked against xterm's `XTerm-col.ad`, `256colres.pl` and X11
`rgb.txt`. C3's licence and files were checked: unscii README "Public Domain
(or CC-0)" except the GPL `-full` variants; viznut/unscii commit 257b4df
`fontfiles/unscii-8.hex` and `unscii-16.hex` match the copies on
viznut.fi byte for byte.

## A. Ports and registers

**A1 · Register selection past 0xFF.** Auto-advance after a data access from
0xFF: wrap to 0x00, or stay?
*Recommend:* wrap to 0x00 (simplest; nothing useful lives there).

**A2 · Reading back writable registers.** Unstated.
*Recommend:* every writable register reads back its last written value; for
shadowed (S) registers that is the pending value, not the one on screen.
Write-1-to-clear bits (`IRQ_STATUS`) and trigger bits (`CTRL.COMMIT`,
`CTRL.RESET`, `BLT_OP`) read as their status instead (below).

**A3 · VRAM addresses at or beyond `VRAM_SIZE`.** `ADDR`, `BASE`, `PATTERN`
and blitter addresses are 24-bit; VRAM may be 256 KiB.
*Recommend:* all VRAM addresses wrap modulo `VRAM_SIZE` (a power of two), for
CPU access, display fetch and blitter alike. Predictable, and cheap in
hardware (a mask).

**A4 · Pointer stepping.** `ADDR + STEP` arithmetic width.
*Recommend:* 24-bit wrap, then A3's mask on use. `STEP` is signed 16-bit, so
`STEP = 0xFFFF` walks backwards.

**A5 · Writing a multi-byte `ADDR`.** "Writing any byte restarts the pointer
and prefetches": three prefetches for a three-byte write.
*Recommend:* keep it; state that the prefetch after the last byte written is
the one that counts. (No change, a sentence.)

**A6 · `PAL_DATA` sequencing.** When does R/G/B restart; does reading work?
*Recommend:* writing `PAL_INDEX` restarts at R. Reads stream R, G, B the same
way, from the stored 24-bit value (even when the implementation shows fewer
bits). Palette writes take effect immediately, not at vertical blank, so
mid-frame palette changes are possible.

## B. Layers and pixels

**B1 · Where a layer sits, and "natural width".** The spec never says the
layers are anchored to the window.
*Recommend:* layer pixel (0, 0) is at the window's top-left, before scroll.
A layer pixel is (scale H × scale V) output pixels. Natural `STRIDE` (when
`STRIDE` = 0) is the visible width in bytes: ceil(window W / scale H) × bpp / 8
for bitmaps, columns × 2 for text and tile maps, where columns =
ceil(window W / (8 × scale H)).

**B2 · Scrolling past the data: wrap or run on?** No map height exists, and
tile games want wrap-around.
*Recommend:* horizontal wraps within the row: X modulo (`STRIDE` in pixels,
or map columns for text/tile). Vertical runs on linearly (`BASE` + row ×
`STRIDE`), wrapping only at `VRAM_SIZE`. A program that wants vertical wrap
sizes its map to fill the scroll range. (Alternative: add a `MAP_ROWS`
register in L+E/L+F for full wrap. Decide now; it changes the register map.)

**B3 · Transparency: which layer, which value.** "Colour index 0 of L1 can be
transparent, showing L0, then the backdrop."
*Recommend:* `TYPE` bit 5 works on both layers (a transparent L0 pixel shows
the backdrop). Transparency tests the raw pixel value before `PAL_OFFSET` or
the tile palette bank is added: pixel value 0 for bitmap and tile, a 0
nibble for text (so text background 0 is transparent).

**B4 · Tile palette bank at 1 and 8 bpp.** Defined only for 2 and 4 bpp.
*Recommend:* bank × 2 at 1 bpp; ignored at 8 bpp.

**B5 · `SCALE` values 5–7.**
*Recommend:* treated as 4 (×16). Same for any other reserved field values:
documented as "reserved, behave as …" so implementations agree.

**B6 · Glyph bit order.** Bitmap packing is MSB first; glyphs aren't stated.
*Recommend:* glyph byte bit 7 is the leftmost pixel. Tile rows likewise.

**B7 · Window larger than the screen or W/H = 0.**
*Recommend:* clipped to 640 × 480; W or H = 0 shows backdrop only.

## C. Reset state and VRAM contents

These decide what a conformance frame hash sees after power-on.

**C1 · The 16 classic colours.** "xterm layout" leaves the RGB values open.
*Recommend:* xterm's defaults: 000000 cd0000 00cd00 cdcd00 0000ee cd00cd
00cdcd e5e5e5 / 7f7f7f ff0000 00ff00 ffff00 5c5cff ff00ff 00ffff ffffff.
Cube levels 00 5f 87 af d7 ff; grey ramp 08 + 10 × i (08 to ee). To be
checked against xterm's sources before it goes into SPEC.md.

**C2 · Default colours.** "Light grey on dark blue."
*Recommend:* attribute 0x47 (7 on 4). `BACKDROP` default 4 so the border
matches; L1 `PAL_OFFSET` 0.

**C3 · The fonts.** Which glyphs live at `VRAM_SIZE` − 6 KiB / − 4 KiB?
Conformance hashes depend on them, and they ship in firmware, so the licence
must fit MIT.
*Recommend:* a public-domain font with both sizes, e.g. unscii-8 and
unscii-16 (licence to be confirmed), codes 32–126 ASCII, 0–31 and 128–255
the CP437 shapes (box drawing, blocks) where the font has them, otherwise
blank. The model ships the same bitmaps as the firmware.

**C4 · The banner.** Content not given.
*Recommend:* exact text, row 0 from column 0: `COSMAC VDP v0.2  256K`
(version and VRAM size in KiB). All other map cells: space (0x20) with
attribute 0x47. VRAM outside the map and fonts: 0.

**C5 · What `CTRL.RESET` and /CLEAR restore.**
*Recommend:* registers, palette and shadow state only. VRAM (including fonts
and banner) is written only at power-on, so a host reset keeps its picture
and any loaded font.

**C6 · Interrupt and flag defaults.** Not stated.
*Recommend:* `IRQ_ENABLE` 0, `IRQ_STATUS` 0, `IRQ_LINE` 0, `FLAG_SRC` 0,
pointers 0 with step 1, `PAL_INDEX` 0, selected register 0.

## D. Timing and interrupts

**D1 · The video frame.** Needed for `VBLANK`, `IRQ_LINE` and commits.
*Recommend:* state CEA-861 640 × 480p timing: 800 × 525 clocks, lines 0–479
visible, 480–524 blanking (`VBLANK` = 1). "Start of vertical blank" is the
start of line 480; shadow registers apply there.

**D2 · Interrupt status versus enable.**
*Recommend:* `IRQ_STATUS` bits latch on their event whether enabled or not.
/INT is asserted while (`IRQ_STATUS` & `IRQ_ENABLE`) ≠ 0; `STATUS.IRQ` is that
same condition. Events: vertical blank = start of line 480; line match = the
start of line `IRQ_LINE`; blitter done = the blitter finishing.

**D3 · `STATUS.LINE`.** "The raster has passed `IRQ_LINE` this frame."
*Recommend:* set at the start of line `IRQ_LINE`, cleared at the start of
line 0.

**D4 · /FLAG polarity.** EF inputs read 1 when the pin is low.
*Recommend:* state that /FLAG is pulled low while the selected condition is
true, so `B2` (say) branches during vertical blank. `FLAG_SRC` 4–255
reserved: /FLAG released.

## E. Blitter

**E1 · Timing in the model.**
*Recommend:* the spec gives no speed; programs must poll `BUSY` or wait for
the interrupt. The reference model finishes each operation at once (`BUSY`
never seen set, done IRQ latched at once). Conformance tests must not depend
on blitter timing.

**E2 · Unused `BLT_OP` values and writes while busy.**
*Recommend:* `BLT_OP` 3–255 do nothing. Writes to blitter registers while
`BUSY` is set are ignored (rather than "must not").

**E3 · Units.** `BLT_W` in bytes, strides in bytes, all addresses through A3's
mask, so a blit can't escape VRAM. (Clarification only.)
