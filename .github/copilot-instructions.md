# Copilot Instructions

## Project Overview

FPGA projects targeting the Lattice iCE40HX1K on an iCEstick evaluation board (12 MHz clock, TQ144 package). Each `.v` file is a self-contained, single-module design — all RTL for a project lives in one Verilog file with no submodule hierarchy.

Current designs:
- **fireflies** (default) — Firefly synchronization simulation with PWM LEDs, I2S audio, and UART telemetry
- **musicbox** — Algorithmic wind chimes with sine wavetable I2S audio and Haas stereo

## Build Commands

Requires the open-source iCE40 toolchain: Yosys, nextpnr-ice40, IceStorm (icepack/iceprog).

```bash
make                        # build default project (fireflies)
make PROJ=musicbox          # build musicbox instead
make prog                   # flash bitstream to iCEstick via USB
make timing                 # run static timing analysis (icetime)
make clean                  # remove all build artifacts
```

The toolchain flow is: Yosys (synthesis) → nextpnr-ice40 (place & route) → icepack (bitstream).

## Monitor TUI

`monitor.py` is a Python serial TUI for the fireflies UART telemetry (115200 8N1 on `/dev/ttyUSB1`). Requires `pyserial`.

```bash
python monitor.py           # default: /dev/ttyUSB1
python monitor.py -p /dev/ttyUSB0  # alternate port
```

## Architecture Conventions

- **Flat design** — No Verilog submodules. Each project is a single `module` in a single `.v` file. All subsystems (DDS oscillators, audio pipeline, I2S serializer, UART, PWM) are implemented inline.
- **Pin constraints** — Shared `icestick.pcf` defines the same port names across projects (`clk`, `led[4:0]`, `i2s_*`, `uart_tx`). New designs should use this same interface.
- **Time-multiplexed pipelines** — Arithmetic is shared across channels using clock-cycle indexing (e.g., 5-channel audio processed 1 channel/clock). Index registers like `fly_raddr`/`fly_proc` track the pipeline stage.
- **BRAM for state** — Phase accumulators and per-channel state are stored in inferred BRAM (SB_RAM256x16) rather than register arrays to fit in the 1280-LUT budget.
- **Resource-constrained** — The iCE40HX1K has only 1280 logic cells. Designs run at ~95% utilization. Avoid adding logic without removing something else.
- **DDS tone generation** — Frequencies are produced via direct digital synthesis (phase accumulator + tuning word). Audio uses 16-bit samples at 46.875 kHz over standard I2S format.
