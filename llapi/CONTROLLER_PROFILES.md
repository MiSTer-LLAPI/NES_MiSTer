# NES LLAPI controller compatibility

## Scope and status

This change extends the existing NES LLAPI core at
[`153f7f5877cecd36643c9663056297cbc3d2131a`](https://github.com/MiSTer-LLAPI/NES_MiSTer/tree/153f7f5877cecd36643c9663056297cbc3d2131a).
Eight physical controller types now select a gamepad mapping automatically from
a complete LLAPI report. USB supplies functions absent on that physical pad,
independently for each player. No profile menu is added, and detection does not
change the selected NES peripheral mode.

**This is source-level gamepad compatibility. It does not emulate a native NTT
keypad on NES.** The added numeric buttons are ignored by the standard NES pad
path. Quartus compilation, fitting, full-core timing, physical CDC analysis and
real controller/adapter tests remain pending. The five functional simulation
cases pass, including 44,258 mapping/peripheral assertions and 140 assertions
from 30 actual pin-level reports. This change produces no RBF or Update All
release by itself.

## Automatically selected gamepad mappings

Raw numbers are zero-based LLAPI button positions. Identities come from the
manufacturer's pinned [DeviceBuddy type table][types]; button positions use
Ulao's [global mapping table][mapping]. Their translation to NES A/B/Select/Start
is an explicit target-specific binding, not a claim that the original consoles
use the NES button layout.

| Physical controller | Type | NES A | NES B | Select | Start | Directions |
|---|---:|---|---|---|---|---|
| Jaguar | 11 | A: raw7 | B: raw1 | Option: raw4 | Pause: raw5 | HAT |
| Coleco | 1 | Right: raw1 | Left: raw0 | USB | USB | HAT |
| Coleco Super Action | 34 | Red: raw1 | Yellow: raw0 | USB | USB | HAT |
| Atari7800 pad | 4 | Right: raw1 | Left: raw0 | USB | USB | HAT |
| Intellivision | 14 | Top: raw1 | Bottom left: raw0 | USB | USB | X/Y |
| Atari5200 | 6 | Bottom: raw1 | Top: raw0 | USB | Start: raw4 | X/Y |
| Atari keypad | 43 | USB | USB | USB | USB | USB |
| SNES NTT Data | 47 | A: raw1 | B: raw0 | Select: raw4 | Start: raw5 | HAT |

All HAT values 0–7 include their diagonals; every other value is neutral.
Intellivision and Atari5200 use unsigned X/Y bytes with strict thresholds
`<50` and `>200`, including a neutral result at 50 and 200. This reduces those
analog/disc controllers to the NES digital direction input. It does not preserve
a sixteen-position Intellivision disc or establish hardware calibration.

The Atari5200 Start/Pause order and axis orientation remain provisional because
the global mapping and [DeviceBuddy layout][layout5200] disagree. The binding
above follows the explicit contract used by the concurrent Jaguar/Atari profiles;
captures from the installed adapter firmware must settle the physical behaviour.

Jaguar C, SAC Purple/Blue, Intellivision's third action, Atari5200 Pause/Reset and
the unused NTT face/shoulder/extra buttons receive no invented NES function.
The raw twelve-key range 8–19 (`1`–`9`, `*`/Clear, `0`, `#`/Enter) never becomes
Start, Select, reset, a savestate request, an FDS disk change or a PowerPad input.
The SAC spinner is not implemented by these pad profiles.

Native NES type18 and all other valid legacy generic types keep the original
eight-bit mapping: raw1→A, raw0→B, raw4→Select, raw5→Start and normalized
raw27/26/25/24→Up/Down/Left/Right. The existing type3/type8 Select exception
continues to use raw6. Types0 and255 remain invalid in this NES core, including
type0 reports containing button activity.

## Player identity and USB complements

| Logical slot before the existing swap | Input composition |
|---|---|
| P1 | Physical LLAPI port1 plus USB0 for missing functions |
| P2 | Physical LLAPI port2 plus USB1 for missing functions |
| P3 | USB2 |
| P4 | USB3 |

A held USB button cannot keep an LLAPI-owned action pressed after its physical
button is released. The composition is `(USB & ~owned_functions) | LLAPI`.
Invalid, disconnected, partial or disabled reports own no gamepad functions.
The Atari keypad owns none of the standard NES pad functions, so all of that
player's USB pad remains available.

This corrects two behaviours in the previous wrapper: enabling LLAPI shifted USB
controllers into other players' slots, and disabling both LLAPI ports zeroed all
four gamepads instead of passing USB through. The corrected allocation remains
stable with only physical LLAPI port2 connected. The original `Swap Joysticks`
operation still swaps the first two composed pad words. FourScore's third/fourth
words and signature bytes use the existing serializer unchanged.

For the eight new profiles the physical OSD shortcut is Down + Start + B. Jaguar
therefore uses Pause and B; Atari5200 uses Start and its top action. All three
inputs must come from the LLAPI report. USB does not complete this shortcut.
Pads without a physical Start continue to use normal USB/menu access. Generic
controllers retain the old raw Down + raw5 + raw0 shortcut. Numeric keys do not
participate in either shortcut.

## Existing peripherals

The [base wrapper][wrapper] already supported Zapper type28 and paddle types
7/30/41/42. Their peripheral paths remain present:

- Zapper trigger raw0 and inverted light raw1 still reach the existing `$4017`
  bits, with physical port1 priority over port2 and the prior USB/mouse fallback.
  Zapper fast polling remains in the 50MHz driver domain. Its absent standard
  gamepad functions can be supplied by the same player's USB pad.
- Paddles retain the dial byte, the original four-candidate allocation and its
  motion-based selector. Raw0 or normalized raw24 supplies the original A/trigger
  action; other gamepad functions are available from the same player's USB input.
  Every paddle identity now requires a valid report. Ordinary gamepad buttons and
  stale disconnected reports cannot activate the paddle trigger.
- The selected paddle, PowerPad and Family Trainer modes retain their existing
  priorities in the peripheral pin multiplexer. The original serial shift logic,
  Miracle Piano UART word, microphone input, FDS inputs and savestate USB path
  are unchanged. Existing disabled SNAC/Famicom-keyboard wiring is not enabled
  by this change.

The physical USER_IO wiring remains latch/data on 0/1 and 4/5, with the OSD LED
on pin2. Unused pins3/6 are explicitly released.

## NTT boundary

[DeviceBuddy][types] distinguishes ordinary SNES27, SNES NTT47, native NES18
and Famicom NTT71. The SNES NTT47 profile above uses only its compatible gamepad
subset. Famicom NTT71 retains the existing generic mapping; it is not silently
treated as SNES NTT47.

The inspected NES [wrapper][wrapper] serializes an ordinary eight-button pad,
plus the existing FourScore/peripheral paths, into the [core's `$4016`/`$4017`
inputs][nesio]. It has no NTT identity/keypad transaction path. The available
primary [DaemonBite NTT implementation][ntt] describes the SNES NTT extended
32-bit controller transaction; that is not a Famicom NTT protocol specification.
No verified NES/Famicom NTT protocol and corresponding core path were established
for this change, so native NTT transactions and numeric-key delivery are outside
its implementation.

## Complete reports and CDC

The NES legacy driver was compared with the other cores before modification:
its original SHA256 is
`102ea7baf5e87f4b4b6279018d83ef97fd65f439258a70012a46d34e152b6a5a`.
It has an additional `fast` input for lightguns. That input, poll scheduler,
command bytes and every protocol timing constant are retained.

The driver now commits identity, buttons and all analog bytes together after
byte12 of a requested thirteen-byte status report. `LLAPI_VALID` identifies a
complete report, and `LLAPI_UPDATE` marks publication. A changed identity first
revokes validity, so old payload bytes cannot be decoded under a new type.
Partial reads, timeouts, disable and reset release the report. An unsolicited
packet cannot replace the last requested status. HAT values outside 0–7 cannot
alias a direction. The existing mode-dependent analog-to-direction update also
publishes an update if that legacy mode is used.

A four-phase level handshake transfers each 112-bit record into the NES core
clock domain before pad, OSD, lightgun or paddle decoding. A queued invalidation
is delivered before reconnect data. Reset and OSD disable assert both domain
resets together; each release is synchronized. PLL lock loss also discards a
held report. The shared MIT mailbox, pin-only test peer and CDC regression are
reused from the concurrent Atari/Coleco work.

The raw mailbox preserves registers with no downstream fanout, including unused
analog bytes. Scoped QIP assignments disable retiming, duplication and automatic
asynchronous pipelining inside that mailbox. The additive SDC, adapted from the
GPL-compatible Coleco constraints, requires exact unique endpoints and requests
8ns physical net bounds for 108 nonconstant payload bits plus validity per port
and both handshake directions: 222 bounds total. The permanent zero button bits
31:28 are excluded. Existing PLL, core SDC and platform clock groups are unchanged.

**Functional simulation and the endpoint-selection test are not a physical CDC
pass.** The net bound does not include any inserted data mux or prove full-path
margin. Fitted endpoint inventories, full bundled paths, setup/hold, uncertainty,
operating corners and ordinary full-core timing need Quartus reports before a
release can be accepted.

## Reproducible tests

Run with Icarus Verilog and Tcl available:

```sh
python3 llapi/tests/run_tests.py --output /tmp/nes-llapi-validation.json
```

Alternatively set `IVERILOG` and `VVP` to their executable paths. The runner
extracts the actual mapping, peripheral and serial blocks from `NES.sv`; it does
not maintain a substitute top-level implementation. The pin-level integration
fixture instantiates the real legacy drivers and mailbox and exchanges status
packets only through open-drain latch/data pins.

Coverage includes all eight profiles on both ports, every numeric-key
combination, all HAT bytes, full X/Y ranges, all other identities' legacy button
maps, invalid and partial reports, type-change barriers, unsolicited frames,
disconnect/OSD/PLL reset, Zapper fast polling and polarity, paddle candidate
selection/validity, same-player USB, swap, FourScore signatures, Piano, microphone,
PowerPad and Family Trainer. The generic mailbox regression runs at destination
half-periods of 7/23/24ns with a 10ns source half-period, including a stalled
destination and rapid invalidation/reconnect. Tcl checks exact physical endpoint
selection and rejects missing, duplicate or ambiguous matches.

The runner also compares the menu, clock configuration, waveform constants,
fast scheduler, existing serializer, special-input and savestate paths against
the pinned base. Source hashes are written into the validation receipt.

[types]: https://github.com/ulao/DeviceBuddy/blob/ebebde02951e61784d5d69d52e54f45d07fdb6ca/bliss_box_api.js
[mapping]: https://docs.google.com/spreadsheets/d/1Bk3j5kaKfV1tOfzCq3GLKFsff027RdmwOuSfBLM3Ims/edit?usp=sharing
[layout5200]: https://github.com/ulao/DeviceBuddy/blob/ebebde02951e61784d5d69d52e54f45d07fdb6ca/controllers/atari5200.layout
[wrapper]: https://github.com/MiSTer-LLAPI/NES_MiSTer/blob/153f7f5877cecd36643c9663056297cbc3d2131a/NES.sv
[nesio]: https://github.com/MiSTer-LLAPI/NES_MiSTer/blob/153f7f5877cecd36643c9663056297cbc3d2131a/rtl/nes.v
[ntt]: https://github.com/MickGyver/DaemonBite-Retro-Controllers-USB/blob/362c9d136da174a80986112d689689c5c73bc6c8/SNESNTTControllersUSB/SNESNTTControllersUSB.ino

## Experimental compilation workflow

The `feature/llapi-controller-profiles` branch has a workflow that runs the
functional regression first, then compiles the explicit `NES` revision
in a digest-pinned Quartus container. To reproduce the compile locally:

```sh
python3 llapi/build_candidate.py --revision NES --output /tmp/NES-llapi-build
```

Use a new empty output directory and a clean committed source tree. The helper
records the source commit/tree, hashes of all tracked inputs, original compiler
reports, generated build ID, and any newly generated RBF. A fresh RBF is retained
even if compilation or timing later fails; stale or empty files are never accepted.
The workflow uploads this evidence on failure as well as success.

`compile_and_timing_passed` requires a successful compiler result, a fresh RBF
and finite, nonnegative setup, hold, recovery, removal and minimum-pulse-width
slack in every reported row. It does **not** establish full-path CDC acceptance:
`physical_cdc_passed`, `candidate_accepted` and `stable_accepted` remain false
until the separate physical and hardware work is complete. These original
project clock/corner settings do not automatically cover every runtime mode.
The workflow does not publish to Update All or replace a stable core.

The build-evidence regression can be run with:

```sh
python3 -m unittest discover -s llapi/tests -p test_build_gates.py -v
```
