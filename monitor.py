#!/usr/bin/env python3
"""Firefly Synchronization Monitor — TUI for iCEstick serial telemetry.

Packet format (16 bytes, ~11 Hz):
  0x55  sync
  5 × { phase_hi[7:0], phase_lo[7:0], bright[7:0] }

Phase[15:0] is the top 16 bits of the 32-bit DDS accumulator.
Flash zone: phase >= 0xE000 (top 3 bits = 111).
"""
import argparse, struct, sys, time

SYNC = 0x55
FLY_BYTES = 3
N_FLIES = 5
PKT_LEN = 1 + N_FLIES * FLY_BYTES  # 16
NOTES = ['A4 ', 'C5 ', 'D5 ', 'E5 ', 'G5 ']
BAR_W = 36

# ANSI helpers
CSI    = '\033['
CLEAR  = f'{CSI}2J{CSI}H'
HIDE   = f'{CSI}?25l'
SHOW   = f'{CSI}?25h'
RESET  = f'{CSI}0m'
BOLD   = f'{CSI}1m'
DIM    = f'{CSI}2m'
FG_Y   = f'{CSI}33m'
FG_R   = f'{CSI}91m'
FG_G   = f'{CSI}92m'
FG_C   = f'{CSI}96m'
BG_R   = f'{CSI}41m'

FIRE   = [f'{CSI}38;5;{c}m' for c in (208, 214, 220, 226, 228)]  # amber palette

def goto(r, c=1):
    return f'{CSI}{r};{c}H'

def phase_bar(phase16):
    """40-char ring showing phase position."""
    pos = int(phase16 / 0x10000 * BAR_W)
    bar = list('·' * BAR_W)
    # mark flash zone (7/8 .. 1)
    fz_start = int(BAR_W * 7 / 8)
    for i in range(fz_start, BAR_W):
        bar[i] = '░'
    bar[pos % BAR_W] = '█'
    return ''.join(bar)

def main():
    ap = argparse.ArgumentParser(description='Firefly sync monitor')
    ap.add_argument('-p', '--port', default='/dev/ttyUSB1')
    ap.add_argument('-b', '--baud', type=int, default=115200)
    args = ap.parse_args()

    try:
        import serial
    except ImportError:
        print('pip install pyserial', file=sys.stderr)
        sys.exit(1)

    ser = serial.Serial(args.port, args.baud, timeout=0.5)
    ser.reset_input_buffer()

    pkts = 0
    t0 = time.monotonic()

    print(HIDE + CLEAR, end='')
    print(f'{BOLD}  Firefly Synchronization Monitor{RESET}')
    print(f'  {DIM}Port: {args.port} @ {args.baud}{RESET}')
    print(f'  {DIM}{"─" * 62}{RESET}')

    try:
        while True:
            # ── sync ──
            while True:
                b = ser.read(1)
                if not b:
                    continue
                if b[0] == SYNC:
                    break

            data = ser.read(N_FLIES * FLY_BYTES)
            if len(data) < N_FLIES * FLY_BYTES:
                continue

            pkts += 1
            flies = []
            for i in range(N_FLIES):
                o = i * FLY_BYTES
                ph = (data[o] << 8) | data[o + 1]
                br = data[o + 2]
                flies.append((ph, br))

            # ── phase spread (handle wraparound) ──
            phases = sorted(f[0] for f in flies)
            gaps = [(phases[(i+1) % N_FLIES] - phases[i]) % 0x10000
                    for i in range(N_FLIES)]
            spread = 1.0 - max(gaps) / 0x10000  # fraction of circle covered
            synced = spread < 0.04

            # ── render ──
            out = goto(5)
            for i, (ph, br) in enumerate(flies):
                pct = ph / 0xFFFF * 100
                flash = ph >= 0xE000
                col = FIRE[i]
                bbar_n = int(br / 255 * 16) if br else 0
                bbar = '█' * bbar_n + ' ' * (16 - bbar_n)
                ind = f'{FG_Y}⚡{RESET}' if flash else '  '
                pbar = phase_bar(ph)
                out += (f'  {col}{NOTES[i]}{RESET} '
                        f'{DIM}ph{RESET} {pct:6.2f}% '
                        f'{DIM}br{RESET} {br:3d} {ind} '
                        f'{col}{bbar}{RESET} '
                        f'{DIM}{pbar}{RESET}\n')

            out += f'\n  Spread: {spread*100:5.2f}%  '
            if synced:
                out += f'{FG_G}{BOLD}● SYNCHRONIZED{RESET}       '
            else:
                out += f'{FG_C}○ synchronizing...{RESET} '

            elapsed = time.monotonic() - t0
            rate = pkts / elapsed if elapsed > 0 else 0
            out += f'\n  {DIM}{rate:.1f} pkt/s    Ctrl-C to quit{RESET}'
            print(out, end='', flush=True)

    except KeyboardInterrupt:
        pass
    finally:
        print(SHOW + RESET + '\n')

if __name__ == '__main__':
    main()
