# COSMAC VDP, AVI Elf II card rev A: JLCPCB order (SMD assembled, THT by hand)

Files: `make pcb-fab` (the `--smd` set, `build/elf2-fab-smd/`) from
`pcb/elf2/cosmac-vdp-elf2.kicad_pcb`. Not yet ordered (parked 2026-12-05).

## Files

| Upload where | File |
|---|---|
| PCB: "Add gerber file" | `build/elf2-fab-smd/cosmac-vdp-elf2-gerbers.zip` |
| Assembly: BOM | `build/elf2-fab-smd/cosmac-vdp-elf2-bom.csv` (37 lines, 83 parts) |
| Assembly: CPL / pick and place | `build/elf2-fab-smd/cosmac-vdp-elf2-cpl.csv` |

## PCB options

- Layers **4**, thickness **1.6 mm**, outer copper **1 oz**, inner **0.5 oz**
- **Impedance control: No** (JLCPCB's standard 4-layer stackup). Every
  stackup chosen for impedance is "Special" and rules out Economic
  assembly. The standard build has about 0.2 mm of prepreg between L1 and
  L2, so our 0.2/0.16 mm pairs come to roughly 93-97 Ω anyway (3313A,
  0.206 mm, gave about 96 Ω; pcb/elf2/README.md). If the page shows a
  stackup with several prepreg sheets (0.5 mm or more) under L1, stop.
- Surface finish **ENIG**
- **Gold fingers: yes**, **30° finger chamfer (bevel)**: the 86-pin edge tab
- Via covering: tented (as designed); min hole is 0.3 mm, so the standard
  process applies (no 4-wire test / TG155 surcharge expected)
- Remove order number: "specify a location" if offered, else leave it

## Assembly options

- **PCBA: yes**, assemble **top side** only (every part is on the top;
  "Economic" if it's offered for this board)
- Parts placed by JLCPCB: every SMD part, 83 of them
- Check the placement preview, rotation and pin 1, especially:
  **L1** (its dot, pad 1, goes to +1V1, as on Raspberry Pi's RP2350B
  minimal board), **U1** (RP2350B QFN-80), **U8/U9** (USON-10), **Y1**,
  **U10/U11** (SOT-23), **U12/U13**, **D1-D4** (cathode bars), **SW3**,
  and that **J2** (HDMI) and **J6** (USB-C) sit at the board edge
- Parts out of stock or "extended" (a small fee each): JLCPCB shows them
  on the BOM page; RP2350B (C42415655) and L1 (C42411119) are the ones to
  watch

## Fitted by hand (not in the BOM)

From `bringup/bom-pcb.csv`; add them to the same order as LCSC parts
(ship with the boards) or buy them anywhere:

| Ref | Part | LCSC | Qty per board |
|---|---|---|---|
| J1 | 2 × 10 box header, 2.54 mm, vertical (XFCN BH254V-20P) | C492444 | 1 |
| JP1-JP8 | 1 × 2 pin header, 2.54 mm | C32713268 | 8 |
| (shunts) | 2.54 mm jumper shunt | C100114 | 8 |
| J3, J4 | optional: 1 × 3 pin header, 2.54 mm (SWD, UART), not fitted by default | any | 0-2 |

## Quote, 2026-12-05 (5 boards, all 5 assembled, Economic)

| | |
|---|---|
| PCB (incl. $25 engineering fee) | $33.20 |
| Economic PCBA | $123.29 |
| of which components (33 lines) | $62.64 |
| of which extended-part fees (15 types, ~$3 each, per order) | $46.35 |
| **Total** | **$156.49** |

Extended types: U1, L1, Y1, U8/U9, J2, J6, R27/R28 (27 Ω 0402), U2/U3,
U4, U5, U6, U10, U11, U13, SW3. Hand-fitting the easy ones (SOIC/SOT,
SW3) would save about $27 in fees, but buying them elsewhere costs about
what JLCPCB charges, and the only plausible Basic swaps (U10, R27/R28) are
worth $3-6: not done. Assembling fewer than 5 cuts the component cost,
not the fees.

**Decided (user):** parked. Order once the breadboard bring-up (stage 1
and the stage 2 bus card) shows the design works; then the spare boards
could sell for $40-50 each.
