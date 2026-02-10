# Firefly Synchronization on iCEstick

A hardware simulation of [firefly synchronization](https://en.wikipedia.org/wiki/Mirollo%E2%80%93Strogatz_model) running on a Lattice iCE40HX1K FPGA (iCEstick evaluation board). Five coupled phase oscillators naturally synchronize their flashing through pulse-coupled interactions — just like real fireflies.

## What It Does

- **5 LED fireflies** blink at slightly different rates (~1.4–1.6 s periods)
- **Phase-gated pulse coupling** gradually pulls them into synchronization
- **PWM brightness** creates smooth flash-then-fade envelopes on each LED
- **I2S audio** — each firefly plays a tone on an A minor pentatonic scale (A4, C5, D5, E5, G5), filtered through a 1-pole IIR low-pass (~2.1 kHz cutoff) with soft-attack envelopes
- **UART telemetry** streams phase/brightness data at ~11 Hz for a live terminal UI
- **Auto-disruption** — every ~45 seconds, an LFSR scrambles the phases so the synchronization process replays from scratch

## Hardware

| Component | Connection |
|-----------|-----------|
| **iCEstick** | Lattice iCE40HX1K-TQ144, 12 MHz oscillator |
| **LEDs** | 4 red (pins 99–96) + 1 green (pin 95), active high |
| **Pmod I2S2** | DAC on PMOD top row: MCLK/LRCLK/SCLK/SDIN (pins 78–81) |
| **UART** | 115200 8N1 on FTDI Channel B (pin 8 TX) → `/dev/ttyUSB1` |

## Architecture

```
12 MHz clk
    │
    ├── 5× Phase Accumulators (32-bit DDS, TW 235–243)
    │       │
    │       ├── Flash Detection (top 1/8 of phase = "flash zone")
    │       ├── Phase-Gated Coupling (2^27 per kick, upper-half only)
    │       └── PWM Brightness (linear decay in flash zone)
    │
    ├── Audio Pipeline (serialized, 1 channel/clock)
    │       ├── 5× Tone DDS (16-bit, 440–784 Hz)
    │       ├── Soft-Attack Envelope (+3/sample ramp, ~1.8 ms)
    │       ├── 1-Pole IIR Filter (cutoff ~2.1 kHz)
    │       └── I2S Serializer (46.875 kHz, 16-bit, standard format)
    │
    ├── UART TX (115200 8N1)
    │       └── 26-byte packets: sync + 5×(phase + brightness)
    │
    └── Disruption Timer (LFSR + 29-bit counter, ~45 s period)
```

**Resource usage:** ~1215 / 1280 logic cells (95%), Fmax well above 12 MHz.

## Building

Requires the open-source iCE40 toolchain: [Yosys](https://github.com/YosysHQ/yosys), [nextpnr](https://github.com/YosysHQ/nextpnr), [IceStorm](https://github.com/YosysHQ/icestorm).

```bash
make          # synthesize, place & route, pack bitstream
make prog     # program the iCEstick via USB
```

## Monitor TUI

A Python terminal UI displays live phase, brightness, and synchronization status:

```bash
pip install pyserial
python monitor.py
```

```
🔥 Firefly Synchronization Monitor
══════════════════════════════════════════════════════════════════
  🔴 Fly 0 (A4)  Phase: 87.91%  Bright: 254  ⚡  [██████████████████████████████]
  🔴 Fly 1 (C5)  Phase: 88.02%  Bright: 251  ⚡  [█████████████████████████████░]
  🔴 Fly 2 (D5)  Phase: 87.95%  Bright: 253  ⚡  [█████████████████████████████░]
  🔴 Fly 3 (E5)  Phase: 88.10%  Bright: 249  ⚡  [█████████████████████████████░]
  🟢 Fly 4 (G5)  Phase: 88.15%  Bright: 248  ⚡  [█████████████████████████████░]

  Phase spread: 0.24%  🔥 SYNCHRONIZED
```

## Design Notes

### Synchronization Model

Each firefly is a 32-bit DDS phase accumulator with a slightly different tuning word (235–243). The "flash zone" occupies the top 1/8 of the phase space. When a firefly enters its flash zone, it advances the phase of every other firefly that is in the upper half of its cycle (but not already flashing) by 2^27 — about 3.1% of a full cycle. This phase-gated coupling creates asymmetric interactions that drive convergence: fireflies near their flash point get pulled forward more effectively than those that just flashed.

### Audio

The audio pipeline is time-multiplexed: a single set of arithmetic (adder, subtractor, shifter) processes all 5 channels sequentially during clock cycles 1–5 of each PWM period. Each voice is a square wave (from tone DDS MSB) amplitude-modulated by a soft-attack envelope, then smoothed by a 1-pole IIR filter (`y += (x-y)>>2`, cutoff ~2.1 kHz). The mix is scaled to 16-bit and serialized over I2S at 46.875 kHz.

### Zero-Crossing & Click Prevention

- Tone phase resets to 0 at flash onset for consistent waveform start
- Per-channel envelope ramps +3/sample (~1.8 ms attack) instead of jumping to full amplitude
- -6 dB per voice headroom prevents clipping when all 5 fire simultaneously

## Files

| File | Description |
|------|-------------|
| `fireflies.v` | Complete RTL — oscillators, coupling, audio, I2S, UART |
| `icestick.pcf` | Pin constraints for iCEstick |
| `Makefile` | Build flow (yosys → nextpnr → icepack → iceprog) |
| `monitor.py` | Python TUI for serial telemetry display |

## License

Public domain. Do whatever you want with it.
