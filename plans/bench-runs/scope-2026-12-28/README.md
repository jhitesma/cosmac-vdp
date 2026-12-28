# Scope captures, 2026-12-28, scope build at 4.0 MHz (Q-28)

Rigol DS1104Z over the LAN (`rig.py`), five single captures of 12 ms at
250 MSa/s, 3 Mpts a channel (`grab.py`; the raw `.npz` files are in
`build/scope/2026-12-28/`, too big for git). CH1 the host clock, CH2 TPB
and CH3 N0 on the Elf bus (slot contacts 32 and 76), CH4 GPIO 45 at the
module. The scope build (`VDP_PIN_AT_STAGE=1`) raises GPIO 45 at a
service's entry and drops it at the first answer staged (or at the
service's end if the answer did not change). Trigger: N0 rising (port 3).
`ana.py` measures every cycle; `analysis.txt` is its output.

Measured (all five captures agree):
- machine cycle 2000 ns; TPB rises 1588 ns into the cycle (6.4 clocks),
  N0 falls 408 ns after TPB.
- TPB -> service entry (GPIO 45 up): 300 ns median for a port-3 cycle.
- entry -> staged: ~1.14 us for a select; TPB -> staged median 1448 ns.
- deadline, taking bus_inp's sample at the INP's N + 40 ns (the
  firmware's figure, not seen on the scope): 2448 ns after the OUT's TPB
  = 9.87 host clocks.
- port-3 cycles staged after that: 0-1.4 % a capture.
- every one of those late cases (11 looked at) came right after a
  service that began 0.16-0.45 us before the cycle's TPB (so not one of
  the bus's: the line doorbell) and staged 1.2-1.5 us after it; the bus
  service then entered ~0.1 us after that pin fell and staged 1.14 us
  later, 2.46-2.73 us after TPB.

## 5.0 MHz (f5cap1-5), the same build and probes

- machine cycle 1588 ns; TPB 1252 ns into it; N0 falls 336 ns after TPB;
  TPB -> entry 304 ns median; TPB -> staged median 1448 ns (the same CPU
  time as at 4 MHz).
- derived deadline 1964 ns after TPB (9.82 clocks); 7.3 % of port-3 cycles
  staged after it (20-42 a capture).
- all 175 late port-3 cycles (4 + 5 MHz) follow a GPIO 45 pulse that began
  before their TPB, with no bus cycle under it: the line doorbell's
  service (~1.6 us from its start to its staging). At 5 MHz it begins a
  consistent 0.6-0.8 us before TPB, and the cases looked at in detail are
  the first I/O cycle after a ~17 us gap with no bus traffic: busworst's
  flow seems to fall into step with the raster, which would make the
  error rate depend sharply on the clock (the model's knife edge between
  5.00 and 5.04 MHz).
