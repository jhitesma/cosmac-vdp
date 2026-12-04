#!/usr/bin/env python3
"""COSMAC VDP card for the AVI Elf II: netlist -> KiCad schematic, with checks.

The bus interface is bringup/buscard.py's (the same parts and pins, read from
it), plus what the perfboard didn't need:

- the RP2350B on the board instead of the Core2350B module, after Raspberry
  Pi's "Hardware design with RP2350" (release 3) and its RP2350B minimal
  design R4-S1: 12 MHz crystal, core regulator inductor, 16 MB flash, 8 MB
  PSRAM on GPIO 47 (as on the module);
- HDMI and USB-C connectors, with ESD arrays;
- the program loader of SPEC 3.4: U5's spare open-drain inverters drive /EF3
  and /EF1 (jumpers JP7, JP8), Q comes in through U3's spare channel;
- the Elf II's 86-pin edge connector (P1) in place of the DM harness and J5.

Every net is drawn as labels on the symbols' pins, so the schematic is a
netlist you can read; draw it tidier in KiCad if you like, the labels keep it
correct. Pin-to-net assignments live here: edit this file, not the
schematic, and regenerate.

Checks (exit 1 on failure):
- every net has two or more pins; pins stacked at one point share a net;
- every RP2350B GPIO matches firmware/src/pins.h;
- every P1 pin used carries the signal the AVI main board gives it
  (from AVIELF2v1 Gerbers, which name the net on each connector pad);
- every part has a footprint, and an LCSC number unless hand-fitted.

Run: python3 pcb/elf2/card.py [--check] [--kicad TMPDIR]
  --check writes nothing and fails if a generated file is stale (make test);
  writes cosmac-vdp-elf2.kicad_sch and .kicad_pro, the project symbol
  library, the edge-connector footprint and the library tables; --kicad also
  runs KiCad's ERC and checks its netlist against this file's."""
import collections, hashlib, importlib.util, math, os, re, sys, uuid

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
sys.path.insert(0, os.path.join(HERE, '..'))
from sexpr import Str, parse, dump, find, findall  # noqa: E402

NAME = 'cosmac-vdp-elf2'
KLIB = os.environ.get('KICAD_SYMBOL_DIR', '/usr/share/kicad/symbols')
PROJ_LIB = 'cosmac_vdp'


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


B = load(os.path.join(ROOT, 'bringup', 'buscard.py'), 'buscard')

# AVI ELF II main board, bus connector P1-P5, all 86 pins: the net names on
# the connector pads in AVIELF2v1-F_Cu.gbr (github.com/awasson/AVI-ELF-II,
# gerbers/ELF-II). Odd pins are on the card's back (B.Cu), even on the front.
AVI_BUS = dict(enumerate((
    '+5V +5V +5V +5V GND CLOCK GND ~CLOCK +8V ~LOAD +8V ~DMA_IN X13 RUN -8V ~DMA_OUT '
    'X17 Q X19 ~INT X21 SC1 X23 ~MWR X25 SC0 X27 TPA X29 ~MRD X31 TPB X33 D7 X35 A7 X37 '
    'D6 X39 A6 X41 D5 X43 A5 X45 D4 X47 A4 I64 D3 I65 A3 I66 D2 I67 A2 I63 D1 X59 A1 X61 '
    'D0 I62 A0 I61 ~EF1 I6C N2 RAM_CE ~EF2 I6D N1 I6E ~EF3 I6F N0 I6B ~EF4 I6A GND SYNC '
    'GND I69 X84 DISP_STAT BUS_CLK').split(), 1))

# P1 pin -> net on this card
P1 = {1: '+5V_BUS', 2: '+5V_BUS', 3: '+5V_BUS', 4: '+5V_BUS', 5: 'GND', 7: 'GND',
      80: 'GND', 82: 'GND', 14: '/CLEAR', 18: 'Q', 20: '/INT', 23: 'X23', 30: 'MRD',
      32: 'TPB', 34: 'D7', 38: 'D6', 42: 'D5', 46: 'D4', 50: 'D3', 54: 'D2', 58: 'D1',
      62: 'D0', 66: '/EF1', 68: 'N2', 70: '/FLAG', 72: 'N1', 74: '/EF3', 76: 'N0'}
P1_SIGNAL = {'+5V_BUS': '+5V', '/CLEAR': 'RUN', '/INT': '~INT', 'MRD': '~MRD',
             '/EF1': '~EF1', '/FLAG': '~EF2', '/EF3': '~EF3'}

# ------------------------------------------------------------------ parts
# ref -> dict(lib, value, fp, lcsc, mpn, mfr, pins {number: net or None})
PARTS = collections.OrderedDict()
FP = {
    'R0402': 'Resistor_SMD:R_0402_1005Metric', 'R0603': 'Resistor_SMD:R_0603_1608Metric',
    'C0402': 'Capacitor_SMD:C_0402_1005Metric', 'C0603': 'Capacitor_SMD:C_0603_1608Metric',
    'C0805': 'Capacitor_SMD:C_0805_2012Metric', 'SOD123': 'Diode_SMD:D_SOD-123',
    'SO20W': 'Package_SO:SOIC-20W_7.5x12.8mm_P1.27mm', 'SO14': 'Package_SO:SOIC-14_3.9x8.7mm_P1.27mm',
    'JP': 'Connector_PinHeader_2.54mm:PinHeader_1x02_P2.54mm_Vertical',
    'H3': 'Connector_PinHeader_2.54mm:PinHeader_1x03_P2.54mm_Vertical',
}
# value -> (lcsc, mfr, mpn), for the common passives (all JLCPCB Basic)
STOCK = {
    ('R0603', '270'): ('C22966', 'UNI-ROYAL', '0603WAF2700T5E'),
    ('R0603', '220'): ('C22962', 'UNI-ROYAL', '0603WAF2200T5E'),
    ('R0603', '2.2k'): ('C4190', 'UNI-ROYAL', '0603WAF2201T5E'),
    ('R0603', '10k'): ('C25804', 'UNI-ROYAL', '0603WAF1002T5E'),
    ('R0603', '5.1k'): ('C23186', 'UNI-ROYAL', '0603WAF5101T5E'),
    ('R0603', '27'): ('C25190', 'UNI-ROYAL', '0603WAF270JT5E'),
    ('R0402', '1k'): ('C11702', 'UNI-ROYAL', '0402WGF1001TCE'),
    ('R0402', '27'): ('C25100', 'UNI-ROYAL', '0402WGF270JTCE'),
    ('R0402', '33'): ('C25105', 'UNI-ROYAL', '0402WGF330JTCE'),
    ('R0402', '10k'): ('C25744', 'UNI-ROYAL', '0402WGF1002TCE'),
    ('C0603', '100n'): ('C14663', 'YAGEO', 'CC0603KRX7R9BB104'),
    ('C0402', '100n'): ('C1525', 'Samsung', 'CL05B104KO5NNNC'),
    ('C0402', '4.7u'): ('C23733', 'Samsung', 'CL05A475MP5NRNC'),
    ('C0402', '15p'): ('C1548', 'FH', '0402CG150J500NT'),
    ('C0805', '10u'): ('C15850', 'Samsung', 'CL21A106KAYNNNE'),
}


def kname(net):
    """buscard.py's active-low '/X' as KiCad's overbar '~{X}' ('/' is KiCad's sheet separator)"""
    return '~{%s}' % net[1:] if net and net.startswith('/') else net


# Parts whose layout is copied from Raspberry Pi's reference board (board.py)
# use that board's own 0402 footprints, so its tracks and zones fit them.
RPI_0402 = {**{r: 'RPi_wide' for r in ('C22', 'C23')},
            **{r: 'RPi' for r in ['C24'] + ['C%d' % i for i in range(25, 37)] + ['C20', 'C21', 'C38',
                                                                             'R34', 'R35', 'R27', 'R28']}}


def part(ref, lib, value, fp, pins, lcsc=None, mfr='', mpn='', fitted=True):
    fp = FP.get(fp, fp)
    pins = {k: kname(v) for k, v in pins.items()}
    if lcsc is None:
        key = (next((k for k, v in FP.items() if v == fp), fp), value)
        lcsc, mfr, mpn = STOCK.get(key, ('', '', ''))
    if ref in RPI_0402:
        fp = '%s:%s_0402_1005Metric_%s' % (PROJ_LIB, 'C' if ref[0] == 'C' else 'R', RPI_0402[ref])
    PARTS[ref] = dict(lib=lib, value=value, fp=fp, lcsc=lcsc, mfr=mfr, mpn=mpn,
                      pins={str(k): v for k, v in pins.items()}, fitted=fitted)


def R(ref, value, a, b, fp='R0603'):
    part(ref, 'Device:R', value, fp, {1: a, 2: b})


def C(ref, value, a, b='GND', fp='C0402'):
    part(ref, 'Device:C', value, fp, {1: a, 2: b})


def bus(ref):
    """pin -> net of a bus card part, as buscard.py has it"""
    return {pin: net for pin, _, net in B.PARTS[ref][1]}


# --- RP2350B (U1)
GPIO = {0: 'UART_TX', 1: 'UART_RX', 10: 'DOE', 11: 'TPB_3V', 28: 'N0_3V', 29: 'N1_3V',
        30: 'N2_3V', 31: 'MRD_3V', 32: 'CLEAR_3V', 33: 'INT_3V', 34: 'FLAG_3V', 35: None,
        36: 'PSEL0', 37: 'PSEL1', 38: 'PSEL2', 39: 'LED', 40: 'LDR_CLK_3V', 41: 'LDR_DAT_3V',
        42: 'Q_3V', 43: None, 44: None, 45: None, 46: None, 47: 'PSRAM_CS'}
GPIO.update({2 + i: 'DOUT%d' % i for i in range(8)})
GPIO.update({20 + i: 'DIN%d' % i for i in range(8)})
HSTX = ['HSTX_D0P', 'HSTX_D0N', 'HSTX_CKP', 'HSTX_CKN', 'HSTX_D2P', 'HSTX_D2N', 'HSTX_D1P', 'HSTX_D1N']
GPIO.update({12 + i: n for i, n in enumerate(HSTX)})   # Pico DVI Sock order, firmware/src/dvi.c
U1_NAMES = {'IOVDD': '+3V3', 'QSPI_IOVDD': '+3V3', 'USB_OTP_VDD': '+3V3', 'ADC_AVDD': '+3V3',
            'VREG_VIN': '+3V3', 'VREG_AVDD': 'VREG_AVDD', 'VREG_PGND': 'GND', 'VREG_LX': 'VREG_LX',
            'VREG_FB': '+1V1', 'DVDD': '+1V1', 'GND': 'GND', 'XIN': 'XIN', 'XOUT': 'XOUT',
            'RUN': 'RUN', 'SWCLK': 'SWCLK', 'SWDIO': 'SWDIO', 'USB_DP': 'USB_DP', 'USB_DM': 'USB_DN',
            'QSPI_SD0': 'QSPI_SD0', 'QSPI_SD1': 'QSPI_SD1', 'QSPI_SD2': 'QSPI_SD2',
            'QSPI_SD3': 'QSPI_SD3', 'QSPI_SCLK': 'QSPI_SCLK', '~{QSPI_SS}': 'QSPI_SS'}
part('U1', 'MCU_RaspberryPi:RP2350B', 'RP2350B',
     PROJ_LIB + ':RP2350B_QFN-80_RPi', {},
     'C42415655', 'Raspberry Pi', 'RP2350B')   # pins filled by name below

# --- memory and clock
part('U12', 'Memory_Flash:W25Q128JVS', 'W25Q128JVSIQ', 'Package_SO:SOIC-8_5.3x5.3mm_P1.27mm',
     {1: 'QSPI_SS', 2: 'QSPI_SD1', 3: 'QSPI_SD2', 4: 'GND', 5: 'QSPI_SD0', 6: 'QSPI_SCLK',
      7: 'QSPI_SD3', 8: '+3V3'}, 'C97521', 'Winbond', 'W25Q128JVSIQ')
part('U13', 'Memory_RAM:APS6404L-3SQRx-SN', 'APS6404L-3SQR-SN', 'Package_SO:SOIC-8_3.9x4.9mm_P1.27mm',
     {1: 'PSRAM_CS', 2: 'QSPI_SD1', 3: 'QSPI_SD2', 4: 'GND', 5: 'QSPI_SD0', 6: 'QSPI_SCLK',
      7: 'QSPI_SD3', 8: '+3V3'}, 'C5333729', 'AP Memory', 'APS6404L-3SQR-SN')
R('R33', '10k', '+3V3', 'PSRAM_CS', 'R0402')       # PSRAM CS pull-up (HW design 3.2)
part('Y1', 'Device:Crystal_GND24', '12MHz', 'Crystal:Crystal_SMD_3225-4Pin_3.2x2.5mm',
     {1: 'XIN', 2: 'GND', 3: 'XOUT_R', 4: 'GND'}, 'C20625731', 'Abracon', 'ABM8-272-T3')
R('R34', '1k', 'XOUT', 'XOUT_R', 'R0402')          # XOUT series (HW design 4)
C('C20', '15p', 'XIN')
C('C21', '15p', 'XOUT_R')

# --- core regulator and decoupling (HW design 2.1, 2.2)
# pad 1 is the dot, to +1V1, as on Raspberry Pi's reference board
part('L1', 'Device:L', '3.3uH', PROJ_LIB + ':L_Abracon_AOTA-B201610S_RPi',
     {1: '+1V1', 2: 'VREG_LX'}, 'C42411119', 'Abracon', 'AOTA-B201610S3R3-101-T')
C('C22', '4.7u', '+3V3')            # VREG_VIN
C('C23', '4.7u', '+1V1')            # regulator output
C('C24', '4.7u', 'VREG_AVDD')       # VREG_AVDD filter
R('R35', '33', '+3V3', 'VREG_AVDD', 'R0402')
for i in range(3):                  # DVDD
    C('C%d' % (25 + i), '100n', '+1V1')
for i in range(10):                 # IOVDD x8, QSPI_IOVDD/USB_OTP_VDD, ADC_AVDD
    C('C%d' % (28 + i), '100n', '+3V3')
C('C38', '100n', '+3V3')            # flash
C('C39', '100n', '+3V3')            # PSRAM

# --- power in: bus 5 V and USB, diode-ORed (as buscard.py), then 3.3 V
part('U11', 'Regulator_Linear:ME6211C33M5', 'ME6211C33M5G-N', 'Package_TO_SOT_SMD:SOT-23-5',
     {1: '+5V_MOD', 2: 'GND', 3: '+5V_MOD', 4: None, 5: '+3V3'}, 'C82942', 'Microne', 'ME6211C33M5G-N')
C('C40', '10u', '+5V_MOD', fp='C0805')
C('C41', '10u', '+3V3', fp='C0805')
C('C42', '10u', '+3V3', fp='C0805')

# --- USB-C (J6)
part('J6', 'Connector:USB_C_Receptacle_USB2.0_16P', 'USB-C', 'Connector_USB:USB_C_Receptacle_HRO_TYPE-C-31-M-12',
     {'A1': 'GND', 'A12': 'GND', 'B1': 'GND', 'B12': 'GND', 'A4': 'USB_VBUS', 'A9': 'USB_VBUS',
      'B4': 'USB_VBUS', 'B9': 'USB_VBUS', 'A5': 'CC1', 'B5': 'CC2', 'A6': 'USB_DP_C', 'B6': 'USB_DP_C',
      'A7': 'USB_DN_C', 'B7': 'USB_DN_C', 'A8': None, 'B8': None, 'SH': 'GND'},
     'C165948', 'Korean Hroparts', 'TYPE-C-31-M-12')
R('R25', '5.1k', 'CC1', 'GND')
R('R26', '5.1k', 'CC2', 'GND')
part('U10', 'Power_Protection:USBLC6-2SC6', 'USBLC6-2SC6', 'Package_TO_SOT_SMD:SOT-23-6',
     {1: 'USB_DP_C', 6: 'USB_DP_C', 3: 'USB_DN_C', 4: 'USB_DN_C', 2: 'GND', 5: 'USB_VBUS'},
     'C2687116', 'UMW', 'USBLC6-2SC6')
R('R27', '27', 'USB_DP_C', 'USB_DP', 'R0402')     # 0402 as on the reference board, whose layout we copy
R('R28', '27', 'USB_DN_C', 'USB_DN', 'R0402')

# --- buttons, LED, debug headers
part('SW1', 'Switch:SW_Push', 'BOOTSEL', 'Button_Switch_SMD:SW_Push_1P1T_XKB_TS-1187A',
     {1: 'BOOT_SW', 2: 'GND'}, 'C318884', 'XKB', 'TS-1187A-B-A-B')
R('R29', '1k', 'QSPI_SS', 'BOOT_SW', 'R0402')
part('SW2', 'Switch:SW_Push', 'RESET', 'Button_Switch_SMD:SW_Push_1P1T_XKB_TS-1187A',
     {1: 'RUN_SW', 2: 'GND'}, 'C318884', 'XKB', 'TS-1187A-B-A-B')
R('R30', '1k', 'RUN', 'RUN_SW', 'R0402')
part('D4', 'Device:LED', 'red', 'LED_SMD:LED_0603_1608Metric', {1: 'GND', 2: 'LED_A'},
     'C2286', 'Hubei KENTO', 'KT-0603R')
R('R31', '1k', 'LED', 'LED_A', 'R0402')
part('J3', 'Connector_Generic:Conn_01x03', 'SWD', 'H3', {1: 'SWCLK', 2: 'SWDIO', 3: 'GND'}, '', fitted=False)
part('J4', 'Connector_Generic:Conn_01x03', 'UART', 'H3', {1: 'UART_TX', 2: 'UART_RX', 3: 'GND'}, '', fitted=False)

# --- HDMI (J2): HSTX through 270 ohm, ESD at the connector
TMDS = ['TMDS_D0P', 'TMDS_D0N', 'TMDS_CKP', 'TMDS_CKN', 'TMDS_D2P', 'TMDS_D2N', 'TMDS_D1P', 'TMDS_D1N']
for i in range(8):
    R('R%d' % (i + 1), '270', HSTX[i], TMDS[i])
part('J2', 'Connector:HDMI_A', 'HDMI', PROJ_LIB + ':HDMI_A_XUNPU_HDMI-001S',
     {1: 'TMDS_D2P', 2: 'GND', 3: 'TMDS_D2N', 4: 'TMDS_D1P', 5: 'GND', 6: 'TMDS_D1N',
      7: 'TMDS_D0P', 8: 'GND', 9: 'TMDS_D0N', 10: 'TMDS_CKP', 11: 'GND', 12: 'TMDS_CKN',
      13: None, 14: None, 15: None, 16: None, 17: 'GND', 18: '+5V_MOD', 19: None, 'SH': 'GND'},
     'C720616', 'XUNPU', 'HDMI-001S')
# Flow-through: each line runs straight over its pin and the NC pin opposite
# (10 opposite 1, 9 opposite 2, 7 opposite 4, 6 opposite 5; TI SLVSBU9), so
# the NC pins carry the same nets.
part('U8', 'Power_Protection:TPD4E05U06DQA', 'TPD4E05U06', 'Package_SON:USON-10_2.5x1.0mm_P0.5mm',
     {1: 'TMDS_D0P', 2: 'TMDS_D0N', 4: 'TMDS_CKP', 5: 'TMDS_CKN', 3: 'GND', 8: 'GND',
      10: 'TMDS_D0P', 9: 'TMDS_D0N', 7: 'TMDS_CKP', 6: 'TMDS_CKN'}, 'C138714', 'Texas Instruments', 'TPD4E05U06DQAR')
part('U9', 'Power_Protection:TPD4E05U06DQA', 'TPD4E05U06', 'Package_SON:USON-10_2.5x1.0mm_P0.5mm',
     {1: 'TMDS_D2P', 2: 'TMDS_D2N', 4: 'TMDS_D1P', 5: 'TMDS_D1N', 3: 'GND', 8: 'GND',
      10: 'TMDS_D2P', 9: 'TMDS_D2N', 7: 'TMDS_D1P', 6: 'TMDS_D1N'}, 'C138714', 'Texas Instruments', 'TPD4E05U06DQAR')

# --- the bus interface, from buscard.py
LOGIC = {'U2': ('74LVC245A', 'SO20W', 'C6080', 'Nexperia', '74LVC245AD,118', '74xx:74HC245'),
         'U3': ('74LVC245A', 'SO20W', 'C6080', 'Nexperia', '74LVC245AD,118', '74xx:74HC245'),
         'U4': ('74AHCT245', 'SO20W', 'C94773', 'Texas Instruments', 'SN74AHCT245DWR', '74xx:74HC245'),
         'U5': ('74LVC06A', 'SO14', 'C460509', 'Diodes Inc', '74LVC06AS14-13', '74xx:74LS06'),
         'U6': ('74HC27', 'SO14', 'C5629', 'Nexperia', '74HC27D,653', '74xx:74LS27')}
for ref, (value, fp, lcsc, mfr, mpn, lib) in LOGIC.items():
    part(ref, lib, value, fp, bus(ref), lcsc, mfr, mpn)
# loader (SPEC 3.4): Q in on U3's spare channel, clock and data out on U5's
PARTS['U3']['pins'].update({'12': 'Q', '8': 'Q_3V', '11': 'GND', '9': None})
PARTS['U5']['pins'].update({'9': 'LDR_CLK_3V', '8': 'LDR_CLK_OD', '11': 'LDR_DAT_3V',
                            '10': 'LDR_DAT_OD', '12': None})
PARTS['U6']['pins'].update({'8': None})
for ref in ['R%d' % i for i in range(11, 23)]:
    v = {'R19': '2.2k'}.get(ref, '220' if int(ref[1:]) <= 18 else '10k')
    R(ref, v, *[bus(ref)[p] for p in '12'])
for ref in ['JP%d' % i for i in range(1, 7)]:
    part(ref, 'Connector_Generic:Conn_01x02', 'jumper', 'JP', bus(ref), 'C32713268', 'hanxia', 'HX PZ2.54-1x2P ZZ')
part('JP7', 'Connector_Generic:Conn_01x02', 'jumper', 'JP', {1: 'LDR_CLK_OD', 2: '/EF3'},
     'C32713268', 'hanxia', 'HX PZ2.54-1x2P ZZ')
part('JP8', 'Connector_Generic:Conn_01x02', 'jumper', 'JP', {1: 'LDR_DAT_OD', 2: '/EF1'},
     'C32713268', 'hanxia', 'HX PZ2.54-1x2P ZZ')
for ref in ['D1', 'D2']:
    d = bus(ref)
    part(ref, 'Device:D_Schottky', 'B5819W', 'SOD123', {1: d['K'], 2: d['A']}, 'C8598', 'JSCJ', 'B5819W SL')
d = bus('D3')
part('D3', 'Device:D', '1N4148W', 'SOD123', {1: d['K'], 2: d['A']}, 'C81598', 'ST(Semtech)', '1N4148W')
for i in range(1, 7):
    C('C%d' % i, '100n', *[bus('C%d' % i)[p] for p in '12'], fp='C0603')
C('C7', '10u', '+5V_BUS', fp='C0805')
part('SW3', 'Switch:SW_DIP_x03', 'PORT', PROJ_LIB + ':SW_DIP_3_XKB_DSIC03LS', bus('SW3'), 'C319040', 'XKB', 'DSIC03LS-P')
j1 = bus('J1')
j1['20'] = None
part('J1', 'Connector_Generic:Conn_02x10_Odd_Even', 'J1', 'Connector_IDC:IDC-Header_2x10_P2.54mm_Vertical',
     j1, 'C492444', 'XFCN', 'BH254V-20P')
part('P1', PROJ_LIB + ':ELF2_BUS', 'Elf II bus', PROJ_LIB + ':ELF2_Bus_Edge_86',
     {n: P1.get(n) for n in range(1, 87)}, '', fitted=False)

# JLCPCB doesn't fit shunts: order with the boards, fit by hand
SHUNTS = ('C100114', 'BOOMELE', '2.54 Short Circuit Cap Closed', 8)


# ------------------------------------------------------------- libraries
_libs = {}


def libfile(name):
    if name not in _libs:
        path = os.path.join(HERE, PROJ_LIB + '.kicad_sym') if name == PROJ_LIB else \
            os.path.join(KLIB, name + '.kicad_sym')
        _libs[name] = parse(open(path).read())
    return _libs[name]


def libsym(lib_id):
    """The symbol definition, 'extends' flattened, power pins visible."""
    ln, sn = lib_id.split(':')
    t = libfile(ln)
    s = next(e for e in findall(t, 'symbol') if e[1] == sn)
    ext = find(s, 'extends')
    if ext:
        base = [x for x in libsym(ln + ':' + ext[1])]
        props = findall(s, 'property')
        out = [e for e in base if not (isinstance(e, list) and e and e[0] == 'property')]
        i = next(k for k, e in enumerate(out) if isinstance(e, list) and e[0] == 'symbol')
        out[i:i] = props
        for e in out:
            if isinstance(e, list) and e[0] == 'symbol':
                e[1] = Str(sn + e[1][len(ext[1]):])
        out[1] = Str(sn)
        s = out
    else:
        s = [x for x in s]
        s[1] = Str(sn)
    return deep(s)


def deep(x):
    return [deep(e) for e in x] if isinstance(x, list) else x


def single_style(s):
    """Copy each unit's 'all body styles' section (Name_u_0) into every body
    style it has (Name_u_1, and Name_u_2 for a De Morgan symbol). KiCad reads
    them as one; some tools (Quilter) read only the numbered styles and so
    miss pins: the RP2350B keeps its 27 power and system pins in RP2350B_1_0."""
    subs = findall(s, 'symbol')
    styles = sorted({int(re.search(r'_(\d+)$', u[1]).group(1)) for u in subs} - {0}) or [1]
    for u in subs:
        m = re.search(r'^(.*)_(\d+)_0$', u[1])
        if not m or m.group(2) == '0':
            continue
        items = [e for e in u[2:] if isinstance(e, list)]
        s.remove(u)
        for st in styles:
            name = '%s_%s_%d' % (m.group(1), m.group(2), st)
            target = next((x for x in findall(s, 'symbol') if x[1] == name), None)
            if target is None:
                s.append(['symbol', Str(name)] + deep(items))
            else:
                target.extend(deep(items))
    return s


def unhide_pins(s):
    single_style(s)
    for u in findall(s, 'symbol'):
        for p in findall(u, 'pin'):
            if p[1] != 'no_connect':
                p[:] = [e for e in p if not (isinstance(e, list) and e and e[0] == 'hide')]
    return s


def units(s):
    """unit -> [(number, name, x, y, angle, type)] for body style 1"""
    common, per = [], collections.defaultdict(list)
    for u in findall(s, 'symbol'):
        un, st = map(int, re.search(r'_(\d+)_(\d+)$', u[1]).groups())
        if st not in (0, 1):
            continue
        for p in findall(u, 'pin'):
            at = find(p, 'at')
            pin = (find(p, 'number')[1], find(p, 'name')[1], float(at[1]), float(at[2]),
                   int(float(at[3])) if len(at) > 3 else 0, p[1], float(find(p, 'length')[1]))
            (common if un == 0 else per[un]).append(pin)
    n = max(per) if per else 1
    return {k: per.get(k, []) + common for k in range(1, n + 1)}


def bbox(s, unit):
    xs, ys = [], []
    for u in findall(s, 'symbol'):
        un, st = map(int, re.search(r'_(\d+)_(\d+)$', u[1]).groups())
        if st not in (0, 1) or un not in (0, unit):
            continue
        for e in u:
            if not isinstance(e, list):
                continue
            if e[0] == 'rectangle':
                for k in ('start', 'end'):
                    xs.append(float(find(e, k)[1])); ys.append(float(find(e, k)[2]))
            elif e[0] == 'polyline':
                for xy in findall(find(e, 'pts'), 'xy'):
                    xs.append(float(xy[1])); ys.append(float(xy[2]))
            elif e[0] == 'circle':
                c, r = find(e, 'center'), float(find(e, 'radius')[1])
                xs += [float(c[1]) - r, float(c[1]) + r]; ys += [float(c[2]) - r, float(c[2]) + r]
            elif e[0] == 'pin':
                at = find(e, 'at')
                xs.append(float(at[1])); ys.append(float(at[2]))
    return min(xs), min(ys), max(xs), max(ys)


def elf2_symbol():
    """cosmac_vdp:ELF2_BUS, the 86-pin Elf II bus: odd pins left, even right."""
    pins = []
    for n in range(1, 87):
        k = (n - 1) // 2
        x, ang = (-15.24, 0) if n % 2 else (15.24, 180)
        name = AVI_BUS[n].replace('~', '~{') + ('}' if AVI_BUS[n].startswith('~') else '')
        pins.append(['pin', 'passive', 'line', ['at', x, -2.54 * k, ang], ['length', 2.54],
                     ['name', Str(name), ['effects', ['font', ['size', 1.016, 1.016]]]],
                     ['number', Str(str(n)), ['effects', ['font', ['size', 1.016, 1.016]]]]])
    prop = lambda k, v, y, hide=False: ['property', Str(k), Str(v), ['at', 0, y, 0],
                                        ['effects', ['font', ['size', 1.27, 1.27]]] + ([['hide', 'yes']] if hide else [])]
    return ['symbol', Str('ELF2_BUS'), ['pin_names', ['offset', 0.762]], ['exclude_from_sim', 'no'],
            ['in_bom', 'yes'], ['on_board', 'yes'],
            prop('Reference', 'P', 3.81), prop('Value', 'ELF2_BUS', -110.49),
            prop('Footprint', PROJ_LIB + ':ELF2_Bus_Edge_86', -113.03, True),
            prop('Datasheet', 'https://github.com/awasson/AVI-ELF-II', -115.57, True),
            prop('Description', 'AVI ELF II 86-pin bus edge connector (odd pins on the back)', -118.11, True),
            ['symbol', Str('ELF2_BUS_0_1'),
             ['rectangle', ['start', -12.7, 1.27], ['end', 12.7, -110.49],
              ['stroke', ['width', 0.254], ['type', 'default']], ['fill', ['type', 'background']]]],
            ['symbol', Str('ELF2_BUS_1_1')] + pins]


# Edge fingers, measured from the AVI ELF II prototyping card's Gerbers
# (gerbers/AVIELF2Prototyping): 1.397 x 8.89 mm on a 2.54 mm pitch, the
# finger's top on the card's shoulder; the tab is 111.506 mm wide and
# 9.017 mm deep. Seen from the front, pin 1/2 is at the right end, 2.413 mm
# from the tab's end; odd pins on B.Cu, even on F.Cu. The footprint origin
# is the middle of the tab, on the shoulder line.
TAB_W, TAB_D, FINGER = 111.506, 9.017, (1.397, 8.89)


def edge_footprint():
    x1 = TAB_W / 2 - 2.413
    pads = []
    for n in range(1, 87):
        x = round(x1 - 2.54 * ((n - 1) // 2), 4)
        side = 'B' if n % 2 else 'F'
        pads.append(['pad', Str(str(n)), 'connect', 'rect', ['at', x, FINGER[1] / 2],
                     ['size', FINGER[0], FINGER[1]], ['layers', Str(side + '.Cu'), Str(side + '.Mask')]])
    h = TAB_W / 2

    def line(a, b, layer, w=0.1):
        return ['fp_line', ['start', *a], ['end', *b], ['stroke', ['width', w], ['type', 'solid']], ['layer', Str(layer)]]

    def text(kind, s, y, layer, hide=False):
        return ['property' if kind else 'fp_text', *( [Str(kind)] if kind else ['user']), Str(s),
                ['at', 0, y, 0], ['layer', Str(layer)]] + ([['hide', 'yes']] if hide else []) + \
               [['effects', ['font', ['size', 1, 1], ['thickness', 0.15]]]]
    fp = ['footprint', Str('ELF2_Bus_Edge_86'), ['version', 20241229], ['generator', Str('cosmac_vdp_card_py')],
          ['layer', Str('F.Cu')],
          ['descr', Str('AVI ELF II 86-pin bus edge fingers (odd pins on B.Cu, pin 1 at +X); '
                        'order gold fingers with a 30 degree bevel')],
          ['attr', 'smd', 'exclude_from_pos_files'],
          text('Reference', 'P1', -2, 'F.SilkS'), text('Value', 'ELF2_BUS', -4, 'F.Fab'),
          line((-h, 0), (-h, TAB_D), 'Dwgs.User'), line((-h, TAB_D), (h, TAB_D), 'Dwgs.User'),
          line((h, TAB_D), (h, 0), 'Dwgs.User'),
          ['fp_text', 'user', Str('1'), ['at', x1, -1.2, 0], ['layer', Str('B.SilkS')],
           ['effects', ['font', ['size', 1, 1], ['thickness', 0.15]], ['justify', 'mirror']]],
          ['fp_text', 'user', Str('2'), ['at', x1, -1.2, 0], ['layer', Str('F.SilkS')],
           ['effects', ['font', ['size', 1, 1], ['thickness', 0.15]]]],
          ['fp_text', 'user', Str('86'), ['at', round(x1 - 2.54 * 42, 4), -1.2, 0], ['layer', Str('F.SilkS')],
           ['effects', ['font', ['size', 1, 1], ['thickness', 0.15]]]]] + pads
    return fp


def netclass(name, track, clear, via=0.5, drill=0.3, pair=None):
    nc = {'name': name, 'track_width': track, 'clearance': clear, 'via_diameter': via,
          'via_drill': drill, 'microvia_diameter': 0.3, 'microvia_drill': 0.1,
          'bus_width': 12, 'wire_width': 6, 'line_style': 0, 'schematic_color': 'rgba(0, 0, 0, 0.000)',
          'pcb_color': 'rgba(0, 0, 0, 0.000)', 'priority': 0}
    if pair:
        nc.update({'diff_pair_width': pair[0], 'diff_pair_gap': pair[1], 'diff_pair_via_gap': 0.25})
    return nc


CHECK = '--check' in sys.argv     # compare the generated files instead of writing them
STALE = []


def emit(path, text):
    if CHECK:
        if not os.path.exists(path) or open(path).read() != text:
            STALE.append(path)
    else:
        open(path, 'w').write(text)


def write_project():
    """Minimal project: KiCad fills in the rest on first save. Track sizes
    for JLCPCB 4-layer (JLC04161H-7628); the differential widths are first
    guesses to check with JLCPCB's impedance calculator (Q-17)."""
    import json
    pro = {'meta': {'filename': NAME + '.kicad_pro', 'version': 3},
           'net_settings': {'meta': {'version': 4},
                            'classes': [netclass('Default', 0.2, 0.1),
                                        netclass('Power', 0.5, 0.1, 0.8, 0.4),
                                        netclass('HDMI', 0.2, 0.1, pair=(0.2, 0.2)),
                                        netclass('USB', 0.3, 0.1, pair=(0.3, 0.15))],
                            'netclass_patterns': [{'netclass': 'HDMI', 'pattern': p} for p in ('TMDS_*', 'HSTX_*')] +
                                                 [{'netclass': 'USB', 'pattern': p} for p in ('USB_DP*', 'USB_DN*')] +
                                                 [{'netclass': 'Power', 'pattern': p} for p in
                                                  ('GND', '+5V_BUS', '+5V_MOD', '+3V3', '+1V1', 'USB_VBUS', 'VREG_LX')]},
           # JLCPCB 4-layer limits (jlcpcb.com/capabilities/pcb-capabilities). Holes are
           # 0.3 mm or more: any smaller via option moves the board to a dearer process
           # (4-wire Kelvin test, TG155), about $33 -> $90 for five boards (2026-12-04).
           'board': {'design_settings': {'rules': {
               'min_clearance': 0.1, 'min_track_width': 0.1, 'min_via_diameter': 0.45,
               'min_through_hole_diameter': 0.3, 'min_via_annular_width': 0.075,
               'min_hole_to_hole': 0.25, 'min_hole_clearance': 0.2, 'min_copper_edge_clearance': 0.3,
               'min_silk_clearance': 0.0, 'min_text_height': 0.8, 'min_text_thickness': 0.12,
               'min_microvia_diameter': 0.2, 'min_microvia_drill': 0.1}}},
           'schematic': {'legacy_lib_dir': '', 'legacy_lib_list': []},
           'sheets': [[str(uid('root')), 'Root']]}
    path = os.path.join(HERE, NAME + '.kicad_pro')
    if not os.path.exists(path):     # KiCad rewrites the project file: create it once, never check it
        open(path, 'w').write(json.dumps(pro, indent=2) + '\n')


def write_project_libs():
    write_project()
    emit(os.path.join(HERE, PROJ_LIB + '.pretty', 'ELF2_Bus_Edge_86.kicad_mod'), dump(edge_footprint()) + '\n')
    sym = ['kicad_symbol_lib', ['version', 20241209], ['generator', Str('cosmac_vdp_card_py')],
           ['generator_version', Str('10.0')], elf2_symbol()]
    emit(os.path.join(HERE, PROJ_LIB + '.kicad_sym'), dump(sym) + '\n')
    _libs.pop(PROJ_LIB, None)
    emit(os.path.join(HERE, 'sym-lib-table'),
        '(sym_lib_table\n\t(version 7)\n\t(lib (name "%s")(type "KiCad")(uri "${KIPRJMOD}/%s.kicad_sym")'
        '(options "")(descr "COSMAC VDP project symbols"))\n)\n' % (PROJ_LIB, PROJ_LIB))
    emit(os.path.join(HERE, 'fp-lib-table'),
        '(fp_lib_table\n\t(version 7)\n\t(lib (name "%s")(type "KiCad")(uri "${KIPRJMOD}/%s.pretty")'
        '(options "")(descr "COSMAC VDP project footprints"))\n)\n' % (PROJ_LIB, PROJ_LIB))


# ------------------------------------------------------------- connectivity
def fill_u1():
    s = units(unhide_pins(libsym('MCU_RaspberryPi:RP2350B')))
    pins = {}
    for num, name, *_ in s[1]:
        if name.startswith('GPIO'):
            pins[num] = GPIO.get(int(re.match(r'GPIO(\d+)', name).group(1)))
        else:
            pins[num] = U1_NAMES[name]
    PARTS['U1']['pins'] = pins


def nets():
    out = collections.defaultdict(list)
    for ref, p in PARTS.items():
        for pin, net in p['pins'].items():
            if net:
                out[net].append((ref, pin))
    return out


def pins_h():
    defs = {m.group(1): int(m.group(2)) for m in
            re.finditer(r'#define\s+PIN_(\w+)\s+(\d+)', open(os.path.join(ROOT, 'firmware', 'src', 'pins.h')).read())}
    want = {}
    for i in range(8):
        want[defs['DOUT_BASE'] + i] = 'DOUT%d' % i
        want[defs['DIN_BASE'] + i] = 'DIN%d' % i
        want[defs['HSTX_BASE'] + i] = HSTX[i]
    for i in range(3):
        want[defs['PSEL_BASE'] + i] = 'PSEL%d' % i
    for k, net in [('UART_TX', 'UART_TX'), ('UART_RX', 'UART_RX'), ('DOE', 'DOE'), ('TPB', 'TPB_3V'),
                   ('N0', 'N0_3V'), ('N1', 'N1_3V'), ('N2', 'N2_3V'), ('MRD', 'MRD_3V'),
                   ('CLEAR', 'CLEAR_3V'), ('INT', 'INT_3V'), ('FLAG', 'FLAG_3V'), ('LED', 'LED'),
                   ('LDR_CLK', 'LDR_CLK_3V'), ('LDR_DAT', 'LDR_DAT_3V'), ('LDR_Q', 'Q_3V')]:
        want[defs[k]] = net
    want[47] = 'PSRAM_CS'
    return want


def check():
    errors = []
    for net, members in sorted(nets().items()):
        if len(members) < 2:
            errors.append('net %s has one pin: %s.%s' % (net, *members[0]))
    for ref, p in PARTS.items():
        s = units(unhide_pins(libsym(p['lib'])))
        have = {num for u in s.values() for num, *_ in u}
        for pin in p['pins']:
            if pin not in have:
                errors.append('%s: no pin %s on %s' % (ref, pin, p['lib']))
        for pin in have - set(p['pins']):
            errors.append('%s pin %s (%s) not assigned (use None for no connection)' % (ref, pin, p['lib']))
        if not p['fp']:
            errors.append('%s has no footprint' % ref)
        if p['fitted'] and not p['lcsc']:
            errors.append('%s (%s) has no LCSC number' % (ref, p['value']))
    want = pins_h()
    for num, name, *_ in units(libsym('MCU_RaspberryPi:RP2350B'))[1]:
        m = re.match(r'GPIO(\d+)', name)
        if m:
            g = int(m.group(1))
            if g in want and PARTS['U1']['pins'][num] != want[g]:
                errors.append('GPIO%d: card %s, pins.h %s' % (g, PARTS['U1']['pins'][num], want[g]))
    for n, net in P1.items():
        if AVI_BUS[n] != P1_SIGNAL.get(net, net):
            errors.append('P1 pin %d is %s on the AVI main board, not %s' % (n, AVI_BUS[n], net))
    for n in (9, 11, 15):
        if P1.get(n):
            errors.append('P1 pin %d is %s: leave the 8 V pins alone' % (n, AVI_BUS[n]))
    # the bus card's nets must survive (same names, same chips)
    for ref in ('U2', 'U4', 'R19', 'JP5', 'D3'):
        for pin, _, net in B.PARTS[ref][1]:
            pin = {'K': '1', 'A': '2'}.get(pin, pin) if ref.startswith('D') else pin
            if PARTS[ref]['pins'].get(pin) != kname(net):
                errors.append('%s pin %s: %s here, %s in buscard.py' % (ref, pin, PARTS[ref]['pins'].get(pin), net))
    return errors


# ------------------------------------------------------------- schematic
def uid(*key):
    return Str(str(uuid.UUID(hashlib.md5(('cosmac-vdp-elf2/' + '/'.join(map(str, key))).encode()).hexdigest())))


GROUPS = [
    ['U1'],
    ['U12', 'U13', 'R33', 'C38', 'C39', 'Y1', 'R34', 'C20', 'C21', 'SW1', 'R29', 'SW2', 'R30', 'D4', 'R31', 'J3', 'J4'],
    ['L1', 'R35', 'C22', 'C23', 'C24'] + ['C%d' % i for i in range(25, 38)],
    ['U11', 'C40', 'C41', 'C42', 'D1', 'D2', 'C7', 'J6', 'R25', 'R26', 'U10', 'R27', 'R28'],
    ['J2', 'U8', 'U9'] + ['R%d' % i for i in range(1, 9)],
    ['U2', 'U3', 'U4'] + ['R%d' % i for i in range(11, 19)],
    ['U5', 'U6', 'R19', 'R20', 'R21', 'R22', 'D3'] + ['JP%d' % i for i in range(1, 9)] + ['SW3'] +
    ['C%d' % i for i in range(1, 7)],
    ['J1', 'P1'],
]
FLAGS = ['GND', '+5V_BUS', '+5V_MOD', '+1V1', 'VREG_AVDD', 'USB_VBUS']


def grid(v):
    return round(v / 2.54) * 2.54


def schematic():
    root = uid('root')
    lib_symbols, used = [], []
    syms, labels, ncs = [], [], []

    def add_lib(lib_id):
        if lib_id not in used:
            used.append(lib_id)
            s = unhide_pins(libsym(lib_id))
            s[1] = Str(lib_id)
            lib_symbols.append(s)
        return next(s for s in lib_symbols if s[1] == lib_id)

    def place(ref, lib_id, unit, x, y, props, pins_net, nunits):
        s = add_lib(lib_id)
        sym = ['symbol', ['lib_id', Str(lib_id)], ['at', x, y, 0], ['unit', unit],
               ['exclude_from_sim', 'no'], ['in_bom', 'yes' if not ref.startswith('#') else 'no'],
               ['on_board', 'yes' if not ref.startswith('#') else 'no'], ['dnp', 'no'],
               ['uuid', uid(ref, unit)]]
        for k, (v, dx, dy, hide) in props.items():
            eff = ['effects', ['font', ['size', 1.27, 1.27]]] + ([['hide', 'yes']] if hide else [])
            if k in ('Reference', 'Value'):
                eff.append(['justify', 'left'])
            sym.append(['property', Str(k), Str(v), ['at', x + dx, y + dy, 0], eff])
        for num, *_ in units(s)[unit]:
            sym.append(['pin', Str(num), ['uuid', uid(ref, 'pin', num, unit)]])
        sym.append(['instances', ['project', Str(NAME), ['path', Str('/' + root), ['reference', Str(ref)], ['unit', unit]]]])
        syms.append(sym)
        seen = {}
        for num, name, px, py, ang, typ, ln in units(s)[unit]:
            ex, ey = round(x + px, 4), round(y - py, 4)
            net = pins_net.get(num)
            if (ex, ey) in seen:
                if seen[(ex, ey)] != net:
                    raise SystemExit('%s: pins stacked at one point with nets %s and %s' % (ref, seen[(ex, ey)], net))
                continue
            seen[(ex, ey)] = net
            if net is None:
                if typ != 'no_connect':
                    ncs.append(['no_connect', ['at', ex, ey], ['uuid', uid(ref, 'nc', num, unit)]])
                continue
            la = {0: 180, 180: 0, 90: 270, 270: 90}[ang]
            just = ['justify', 'right' if la in (180, 270) else 'left', 'bottom']
            labels.append(['label', Str(net), ['at', ex, ey, la],
                           ['effects', ['font', ['size', 1.27, 1.27]], just], ['uuid', uid(ref, 'lbl', num, unit)]])

    # layout: groups in columns, units stacked
    x0, col_w_max, sheet_h = 25.4, 0, 0
    x = x0
    for gi, group in enumerate(GROUPS):
        y, col_w = 30.48, 0
        for ref in group:
            p = PARTS[ref]
            s = unhide_pins(libsym(p['lib']))
            us = units(s)
            for unit in sorted(us):
                x1, y1, x2, y2 = bbox(s, unit)
                longest = max([len(p['pins'].get(num) or '') for num, *_ in us[unit]] + [0])
                lab = 1.0 * longest + 3
                w = (x2 - x1) + 2 * lab + 20
                h = (y2 - y1) + 12.7
                if y + h > 560 and y > 30.48:
                    x += col_w
                    y, col_w = 30.48, 0
                sx = grid(x + lab - x1 + 2.54)
                sy = grid(y + y2 + 5.08)
                props = {'Reference': (ref, x2 + 2.54, -y2 - 3.81, False),
                         'Value': (p['value'], x2 + 2.54, -y2 - 1.27, False),
                         'Footprint': (p['fp'], 0, 0, True), 'Datasheet': ('', 0, 0, True),
                         'Description': ('', 0, 0, True), 'LCSC': (p['lcsc'], 0, 0, True),
                         'MPN': (p['mpn'], 0, 0, True), 'Manufacturer': (p['mfr'], 0, 0, True)}
                place(ref, p['lib'], unit, sx, sy, props, p['pins'], len(us))
                y += h
                col_w = max(col_w, w)
                sheet_h = max(sheet_h, y)
        x += col_w + 5.08
    # power flags
    y = sheet_h + 10
    for i, net in enumerate(FLAGS):
        ref = '#FLG%02d' % (i + 1)
        place(ref, 'power:PWR_FLAG', 1, grid(x0 + 30 * i + 10), grid(y), {
            'Reference': (ref, 0, -3.81, True), 'Value': ('PWR_FLAG', 0, 3.81, False),
            'Footprint': ('', 0, 0, True), 'Datasheet': ('', 0, 0, True), 'Description': ('', 0, 0, True)},
              {'1': net}, 1)
    width = x + 25.4
    height = y + 25.4
    paper = next(n for n, (w, h) in [('A3', (420, 297)), ('A2', (594, 420)), ('A1', (841, 594)),
                                      ('A0', (1189, 841))] if width <= w and height <= h)
    sch = ['kicad_sch', ['version', 20250114], ['generator', Str('cosmac_vdp_card_py')],
           ['generator_version', Str('10.0')], ['uuid', root], ['paper', Str(paper)],
           ['title_block', ['title', Str('COSMAC VDP: AVI Elf II card')], ['rev', Str('A (draft)')],
            ['comment', 1, Str('Generated by pcb/elf2/card.py: edit that, not this')],
            ['comment', 2, Str('SPEC.md v0.2; bus interface as bringup/buscard.py')]],
           ['lib_symbols'] + lib_symbols] + labels + ncs + syms + [
           ['sheet_instances', ['path', Str('/'), ['page', Str('1')]]], ['embedded_fonts', 'no']]
    return sch


def verify_with_kicad(tmp):
    """KiCad's own view: ERC has no errors, and the netlist it extracts from
    the drawn schematic is exactly nets()."""
    import json, subprocess
    sch = os.path.join(HERE, NAME + '.kicad_sch')
    errors = []
    os.makedirs(tmp, exist_ok=True)
    erc, net = os.path.join(tmp, 'erc.json'), os.path.join(tmp, 'elf2.net')
    subprocess.run(['kicad-cli', 'sch', 'erc', '--format', 'json', '--severity-error', '-o', erc, sch],
                   check=True, capture_output=True)
    for sh in json.load(open(erc))['sheets']:
        for v in sh['violations']:
            errors.append('ERC: %s (%s)' % (v['description'], '; '.join(i['description'] for i in v['items'])))
    subprocess.run(['kicad-cli', 'sch', 'export', 'netlist', '--format', 'kicadsexpr', '-o', net, sch],
                   check=True, capture_output=True)
    got = {}
    for n in findall(find(parse(open(net).read()), 'nets'), 'net'):
        members = frozenset((find(x, 'ref')[1], find(x, 'pin')[1]) for x in findall(n, 'node')
                            if not find(x, 'ref')[1].startswith('#'))
        got[members] = find(n, 'name')[1].lstrip('/')
    for name, members in nets().items():
        if frozenset(members) not in got:
            errors.append('KiCad netlist: net %s is not as drawn' % name)
        elif got[frozenset(members)] != name:
            errors.append('KiCad netlist: net %s is called %s' % (name, got[frozenset(members)]))
    return errors


def main():
    write_project_libs()
    fill_u1()
    errors = check()
    for e in errors:
        print('FAIL', e)
    out = os.path.join(HERE, NAME + '.kicad_sch')
    emit(out, dump(schematic()) + '\n')
    for path in STALE:
        print('FAIL %s is stale: run make pcb' % os.path.relpath(path, ROOT))
    errors += STALE
    if '--kicad' in sys.argv:
        k = verify_with_kicad(sys.argv[sys.argv.index('--kicad') + 1])
        for e in k:
            print('FAIL', e)
        if not k:
            print('ok   KiCad: no ERC errors, its netlist matches card.py')
        errors += k
    if not errors:
        n = nets()
        print('ok   Elf II card netlist: %d parts, %d nets, GPIO match pins.h, P1 matches the AVI main board'
              % (len(PARTS), len(n)))
    return 1 if errors else 0


if __name__ == '__main__':
    sys.exit(main())
