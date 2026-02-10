# Copilot Instructions

## Build Commands

```bash
make                        # build default project (fireflies)
make PROJ=musicbox          # build musicbox instead
make prog                   # flash bitstream to iCEstick via USB
make timing                 # run static timing analysis (icetime)
make clean                  # remove all build artifacts
```

## Architecture Conventions

- **Flat design** — Each project is a single `module` in a single `.v` file, no submodule hierarchy. All subsystems (DDS, audio, I2S, UART, PWM) are inline.
- **Pin constraints** — Shared `icestick.pcf` defines the same port names across projects (`clk`, `led[4:0]`, `i2s_*`, `uart_tx`). New designs should use this same interface.
- **Time-multiplexed pipelines** — Arithmetic is shared across channels using clock-cycle indexing (e.g., 5-channel audio processed 1 channel/clock).
- **Resource-constrained** — The iCE40HX1K has only 1280 LUTs and 16 BRAM blocks. Always check LUT count after changes.

## Yosys Synthesis Lessons

These are empirically verified on this codebase — do not assume "simpler RTL" means fewer LUTs.

- **Always synthesize before committing.** Check LUT count with: `yosys -p "synth_ice40 -top <module> -json /dev/null" <file>.v 2>&1 | grep SB_LUT4`
- **Constant-value case statements are cheap.** Yosys optimizes 5-way case with constant outputs very well. Replacing `TW0/TW1/TW2/TW3/TW4` selection with arithmetic (`base + fly_proc * 10` via shifts) *increased* LUT count by 17.
- **Bit-concatenation cases are cheap.** A 4-way case that places a value at different bit positions (e.g., `{2'b0, val, 27'b0}` / `{3'b0, val, 26'b0}`) is already optimal. Replacing with a barrel shift *increased* LUT count by 12.
- **Barrel shifters DO help for ternary chains.** An 8-way ternary chain like `(sel==0)?0:(sel==1)?x>>>6:(sel==2)?x>>>5:...` is expensive. Replacing with `x >>> (7 - sel)` saved 39 LUTs in fireflies, 53 in musicbox.
- **3-bit indexed writes on packed regs are expensive.** `in_flash[fly_proc] <= val` where `fly_proc` is 3 bits creates an 8:1 decoder even though only 5 values are used. The explicit 5-way case was 9 LUTs cheaper.
- **Direct bit select is free.** `flash_rise[fly_proc]` to replace a 5-way 1-bit case saved 10 LUTs. Reads are cheaper than writes for indexed access.
