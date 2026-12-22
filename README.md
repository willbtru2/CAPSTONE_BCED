# CAPSTONE_BCED
# Block Code Encoder Decoder (BCED)

UMBC **CMPE 450** Senior Capstone project implementing a standalone, FPGA-based educational hardware/software system for demonstrating linear block error detection and correction.

## Overview

BCED encodes 64-bit binary payloads on an FPGA, transmits the encoded frames to a host-based noisy channel simulator (Sink PC) for controlled error injection, and decodes/corrects the returned frames before sending the recovered payload back to the Source PC for verification.

### Four-Leg Operational Loop
1. **Leg 1 (Source PC → FPGA):** Transmits a 1-byte Start Header (`Bit 7 = 1`, `header[6:3] = Scheme ID`, `header[1:0] = 2'b01`) followed by 8 raw payload bytes (64 bits) over the onboard USB-UART bridge.
2. **Leg 2 (FPGA → Sink PC):** Encodes the payload in the selected codec and serializes the codeword frame (9 or 14 bytes) over the Pmod USBUART interface.
3. **Leg 3 (Sink PC → FPGA):** Injects bit errors (manual or probability-based; SNR planned) in the Channel Simulator GUI and returns the corrupted frame to the FPGA.
4. **Leg 4 (FPGA → Source PC):** Decodes/corrects the frame, latches any detected error on `LED[3]`, and returns the recovered 8-byte payload to the Source GUI for comparison.

## Hardware & Architecture

- **Target FPGA Board:** Digilent **Nexys A7-100T** (`XC7A100T-1CSG324C`, 100 MHz system clock on pin `E3`, active-low `CPU_RESET` on `C12`)
- **Non-Volatile Boot:** Stored in onboard 16 MB Spansion **S25FL128S** Quad-SPI flash (`JP1 = QSPI`) for standalone power-up operation.
- **Serial Interfaces (115,200 baud, 8-N-1):**
  - **Source Link:** Onboard FTDI `FT2232HQ` USB-UART (`C4` RX, `D4` TX)
  - **Sink Link:** Digilent Pmod USBUART (`FT232R`) on Pmod JB bottom row (`F13` TX, `G13` RX, `JP1 = LCL3V3`)
- **RTL Modules (`FPGA/BCED.srcs/sources_1/new/`):**
  - `bced_top.sv`: Top-level datapath, 64-bit `msg_buffer`, 112-bit `snk_buffer`, positional framing, 500 ms inter-byte watchdog timer, and status LEDs (`LED[2:0]` = FSM state, `LED[3]` = error flag)
  - `bced_fsm.sv`: 7-state Moore FSM (`IDLE` → `RD_SOURCE` → `ENCODE_DATA` → `TX_SNK_ENCODED` → `RD_SNK_CORRUPT` → `DECODE_CORRUPT` → `TX_SRC`) with `rx_timeout` recovery
  - `bced_codec_bank.sv`: Input start-pulse demux, parallel codec instances (`parity_codec.sv`, `cyclic_hamming_7_4_codec.sv` with `cyclic7_4_encoder.sv` / `cyclic_hamming_7_4_decoder.sv` / `cyclic_hamming_7_4_syndrome.sv`), and output/frame-size mux routed by `header_reg[6:3]`
  - `uart_rx.sv` / `uart_tx.sv`: Independent Source and Sink UART transceivers with 2-FF synchronizers and start-bit glitch rejection
  - `led_driver.v`: 7-segment display driver (`AN1` = FSM state `0–6`, `AN0` = active Scheme ID)
  - `tb_bced_fsm.sv` / `tb_uart_tx_rx.sv`: SystemVerilog simulation testbenches

## Supported Coding Schemes

| Scheme | Scheme ID | Sink Frame Size | Status |
| :--- | :--- | :--- | :--- |
| **Simple Parity (Even)** | `4'b0001` | 65 bits (9 bytes, 7-bit pad) | Implemented & Verified (`parity_codec.sv`) |
| **Cyclic Hamming (7,4)** | `4'b0010` | 112 bits (14 bytes, 16× parallel LFSR) | Implemented & Verified (`cyclic_hamming_7_4_codec.sv`) |
| **Non-Cyclic Hamming** `(7,4), (15,11), (31,26), (63,57)` | TBD | Up to 18 bytes | Planned (Spring 2027) |
| **Cyclic Hamming** `(15,11), (31,26), (63,57)` | TBD | Up to 18 bytes | Planned (Spring 2027) |
| **Binary Golay (23,12)** | TBD | 144 bits (18 bytes) | Planned (Spring 2027) |

## Verified Performance & Utilization (Vivado 2024.1)

- **Resource Utilization (Synthesized):** **878** Slice LUTs (**1.38%** of 63,400) | **1,528** Slice Registers/FFs (**1.21%** of 126,800) | 0 BRAM | 0 DSPs
- **Timing Closure (Routed @ 100 MHz):** **+3.613 ns** WNS | **+0.104 ns** WHS | **0** failing endpoints across 2,759 endpoints
- **End-to-End Loop Latency:** **5.538 ms** (best-case) to **39.275 ms** (worst-case, default FTDI latency timer) vs. **100.0 ms** ceiling

## Repository Structure

```text
CAPSTONE_BCED/
├── .gitignore
├── README.md
├── bitstreams/
│   └── bced_top_v1.mcs                    # Pre-built Quad-SPI flash image
├── FPGA/
│   ├── BCED.xpr                           # Vivado 2024.1 project file
│   ├── Nexys-A7-100T-Master.xdc           # Active pinout & QSPI constraints
│   ├── BCED_FPGA_Schematic.pdf            # Vivado FPGA schematic
│   ├── BCED_Power.txt                     # Vivado power report
│   ├── BCED_Utilization.txt               # Vivado utilization report
│   ├── timing_report.txt                  # Vivado timing report
│   ├── BCED_Noise.csv / BCED_Noise.txt    # Noise analysis data
│   ├── README.md                          # FPGA-specific documentation
│   └── BCED.srcs/
│       ├── sources_1/new/                 # RTL (.sv/.v), testbenches (tb_*.sv), & waveforms
│       └── utils_1/imports/synth_1/       # Synthesis checkpoint (bced_top.dcp)
└── GUI/
    ├── BCEDGUI.py                         # Source PC GUI
    ├── channelsim.py                      # Sink PC Channel Simulator GUI
    ├── encoder.py / decoder.py            # Host-side reference codecs
    ├── systematichamming.py               # Systematic Hamming logic
    ├── styles.py                          # GUI styling
    └── GUIREADME.md                       # GUI setup & usage notes
```

## Getting Started

### Option A: Standalone Hardware Operation (Pre-Flashed Board)
1. Confirm jumper **`JP1`** on the Nexys A7-100T is set to **`QSPI`** and the Pmod USBUART jumper **`JP1`** is set to **`LCL3V3`** (seated in Pmod JB bottom row, Pins 7–12).
2. Connect the onboard Micro-USB (`J6`) and Pmod USBUART to the host PC(s) and power on `SW16`. The FPGA boots automatically from flash (`DONE` LED ON, 7-segment reads `00`).
3. Run `GUI/BCEDGUI.py` (Source GUI) and `GUI/channelsim.py` (Sink Channel Simulator), select the respective COM ports (115,200 baud, 8-N-1), choose a coding scheme, and send a payload.

### Option B: Flash Pre-Built Image or Rebuild from Source (Vivado 2024.1)
1. Clone the repository and open `FPGA/BCED.xpr` in **Vivado 2024.1** (or open Hardware Manager directly to flash the pre-built `bitstreams/bced_top_v1.mcs`).
2. If rebuilding from source, verify `bced_top` (`FPGA/BCED.srcs/sources_1/new/bced_top.sv`) is set as Top, confirm `FPGA/Nexys-A7-100T-Master.xdc` is active, ensure `-bin_file` is enabled under **Project Settings → Bitstream**, and run Synthesis, Implementation, and Generate Bitstream.
3. Generate the `.mcs` image (`SPIx4`, `16 MB`, `s25fl128sxxxxxx0-spi-x1_x2_x4`) or select `bitstreams/bced_top_v1.mcs`.
4. In Hardware Manager, remove any auto-detected BPI flash (`28f00am29ew-bpi-x16`), add `s25fl128sxxxxxx0-spi-x1_x2_x4`, program the `.mcs` file, and power-cycle with `JP1 = QSPI`.

## Project Milestones

- **Fall 2026 (Completed):** System Artifacts (SBD, MSD, IEM, FSD, DFD, Network Diagram), SRS & SOW Drafts, SRR, PDR, SDD Draft, Latency & Resource Analyses, Simple Parity + Cyclic Hamming `(7,4)` integration, Quad-SPI non-volatile boot, and Fall Prototype Demo.
- **Spring 2027 (Upcoming):** Remaining Hamming & Binary Golay `(23,12)` codecs, SNR-based error insertion, SRS/SOW/SDD Finalization, Critical Design Review (CDR, Mar 2027), and Final Product Delivery (May 2027).

## Team & Acknowledgments

- **Developers:** Kendrick Chevez, Nyi Thu Kha, Hazael Magino, Sumvritha Sunil, William Truitt
- **Advisor/Chief Engineer:** Dr. E. F. C. LaBerge — UMBC CMPE 450 Capstone
