# BCED FPGA Hardware & RTL Documentation

This directory contains the Vivado 2024.1 FPGA project, SystemVerilog/Verilog RTL sources, simulation testbenches, XDC pin/configuration constraints, and hardware verification reports for the **Block Code Encoder Decoder (BCED)** on the **Digilent Nexys A7-100T** (`xc7a100tcsg324-1`).

## Directory Contents

```text
FPGA/
├── BCED.xpr                                          # Vivado 2024.1 project file
├── Nexys-A7-100T-Master.xdc                          # Active pinout & Quad-SPI bitstream constraints
├── BCED_FPGA_Schematic.pdf                           # Synthesized RTL schematic
├── BCED_Power.txt                                    # Vivado power analysis report (baseline, 0.111 W)
├── BCED_Utilization.txt                              # Vivado utilization report (baseline, 209 LUTs / 593 FFs)
├── timing_report.txt                                 # Vivado timing report (baseline)
├── BCED_Noise.csv                                    # Simultaneously Switching Noise (SSN) report (CSV)
├── BCED_Noise.txt                                    # Simultaneously Switching Noise (SSN) report (text)
├── parityencoderpseudocode                           # Early parity encoder design notes
├── README.md                                         # This file
└── BCED.srcs/
    ├── sources_1/
    │   └── new/
    │       ├── bced_top.sv                           # Top-level integration (UARTs, buffers, watchdog, LEDs)
    │       ├── bced_fsm.sv                           # 7-state Moore control FSM with rx_timeout recovery
    │       ├── bced_codec_bank.sv                    # Scheme-ID demux/mux encapsulating all codec engines
    │       ├── parity_codec.sv                       # Scheme 4'b0001: 64-bit even-parity encoder & error checker
    │       ├── cyclic_hamming_7_4_codec.sv           # Scheme 4'b0010: 16x parallel Cyclic Hamming (7,4) wrapper
    │       ├── cyclic7_4_encoder.sv                  # LFSR-based Cyclic Hamming (7,4) encoder (g(x)=x^3+x+1)
    │       ├── cyclic_hamming_7_4_decoder.sv         # Cyclic Hamming (7,4) decoder with 1-bit error correction
    │       ├── cyclic_hamming_7_4_syndrome.sv        # Sequential LFSR 3-bit syndrome calculator (8 cycles)
    │       ├── uart_rx.sv                            # 115,200-baud UART RX with 2-FF sync & glitch rejection
    │       ├── uart_tx.sv                            # 115,200-baud UART TX (8-N-1, 868 clocks/bit @ 100 MHz)
    │       ├── led_driver.v                          # Active-low 7-segment display driver (AN1=state, AN0=scheme)
    │       ├── tb_bced_fsm.sv                        # SystemVerilog testbench for bced_fsm (all 7 states & timeout)
    │       ├── tb_uart_tx_rx.sv                      # SystemVerilog loopback testbench for uart_tx & uart_rx
    │       ├── BCED_FSM WAVEFORM.png                 # Behavioral simulation waveform for bced_fsm
    │       └── UARTtbWaveform.png                    # Behavioral simulation waveform for UART TX/RX loopback
    └── utils_1/
        └── imports/
            └── synth_1/
                └── bced_top.dcp                      # Synthesized Vivado design checkpoint
```

- [Pre-built Quad-SPI flash image](bitstreams/bced_top_v1.mcs)

---

## RTL Architecture
- [Source Files](FPGA/BCED.srcs/sources_1/new)

| Module | File | Role |
| :--- | :--- | :--- |
| **`bced_top`** | `bced_top.sv` | Top-level structural integration: dual 115,200-baud UARTs, 64-bit `msg_buffer`, 112-bit `snk_buffer`, positional framing, 500 ms inter-byte watchdog, and LED diagnostics |
| **`bced_fsm`** | `bced_fsm.sv` | 7-state Moore FSM (`IDLE` -> `RD_SOURCE` -> `ENCODE_DATA` -> `TX_SNK_ENCODED` -> `RD_SNK_CORRUPT` -> `DECODE_CORRUPT` -> `TX_SRC`) with single-cycle `entered` start pulses and `rx_timeout` recovery |
| **`bced_codec_bank`** | `bced_codec_bank.sv` | Input start-pulse demux, parallel codec instances, and output/frame-length mux routed by `header_reg[6:3]` |
| **`parity_codec`** | `parity_codec.sv` | Scheme `4'b0001`: 64-bit even-parity encoder (65-bit codeword, 7-bit pad in 9-byte frame) and odd-bit parity error detector |
| **`cyclic_hamming_7_4_codec`** | `cyclic_hamming_7_4_codec.sv` | Scheme `4'b0010`: `generate` array of 16 parallel `(7,4)` encoders and decoders processing 64 bits into a 112-bit (14-byte) frame |
| **`cyclic_hamming_7_4_encoder`** | `cyclic7_4_encoder.sv` | LFSR-based `(7,4)` cyclic encoder  (g(x)=x^3+x+1) |
| **`cyclic_hamming_7_4_decoder`** | `cyclic_hamming_7_4_decoder.sv` | `(7,4)` cyclic decoder with single-bit error correction |
| **`cyclic_hamming_7_4_syndrome`** | `cyclic_hamming_7_4_syndrome.sv` | Syndrome calculation for `(7,4)` cyclic codewords |
| **`uart_rx` / `uart_tx`** | `uart_rx.sv`, `uart_tx.sv` | 8-N-1 UART transceivers (`868` clocks/bit at 100 MHz); `uart_rx` includes a 2-FF synchronizer and start-bit midpoint glitch rejection |
| **`led_driver`** | `led_driver.v` | Active-low multiplexed 7-segment display driver (`AN1` = FSM state `0–6`, `AN0` = Scheme ID) |

---

## Pin Mapping & Hardware Interfaces

All internal logic runs synchronously on the 100 MHz onboard oscillator (`T_clk = 10 ns`).

| Signal | FPGA Pin | Direction | Board Peripheral / Notes |
| :--- | :--- | :--- | :--- |
| `clk` | `E3` | Input | 100 MHz system clock |
| `rst_n` | `C12` | Input | `CPU_RESET` pushbutton (active-low) |
| `uart_txd_in` | `C4` | Input | Source RX (Onboard `FT2232HQ` USB-UART) |
| `uart_rxd_out` | `D4` | Output | Source TX (Onboard `FT2232HQ` USB-UART) |
| `jb_tx` | `F13` | Output | Sink TX -> Pmod JB Pin 8 (bottom row, Pmod USBUART `RXD`) |
| `jb_rx` | `G13` | Input | Sink RX <- Pmod JB Pin 9 (bottom row, Pmod USBUART `TXD`) |
| `led_state[2:0]` | `H17`, `K15`, `J13` | Output | Discrete `LED[2:0]` mirroring 3-bit FSM `state_code` |
| `led_error` | `N14` | Output | Discrete `LED[3]` sticky channel error flag (clears on End Header or reset) |
| `an[7:0]` | `J17, J18, T9, J14, P14, T14, K2, U13` | Output | 7-segment anodes (active-low; `AN1` = state, `AN0` = scheme) |
| `seg[6:0]` | `T10, R10, K16, K13, P15, T11, L18` | Output | 7-segment cathodes `CA`–`CG` (active-low) |

> **Pmod USBUART Jumper:** Set `JP1` on the Pmod USBUART to **`LCL3V3`** so the Nexys A7 remains powered independently from its Micro-USB port (`J6`).

---

## UART Framing & Watchdog Protocol

Both UART channels run at **115,200 baud, 8-N-1** (`CLK_FREQ_HZ = 100_000_000`, `BAUD_RATE = 115_200`).

- **Positional Header Format (`header[7:0]`):**
  - `header[7]`: `EOS` (`1` = Start Header, `0` = End Header)
  - `header[6:3]`: `Scheme ID` (`4'b0001` = Simple Parity, `4'b0010` = Cyclic Hamming `(7,4)`)
  - `header[2]`: Debug bit (`0`)
  - `header[1:0]`: Sync pattern (`2'b01`)
  - **Common Headers:** Simple Parity (`0x89` Start / `0x09` End); Cyclic Hamming `(7,4)` (`0x91` Start / `0x11` End).
- **Per-Block Flow:** A Start Header latches `header_reg[6:3]` and ingests 8 raw payload bytes (64 bits). After `TX_SRC` returns the 8 recovered bytes, `bced_fsm` returns to `IDLE` so payload bytes cannot alias as an End Header. Sending an End Header clears the sticky `led_error` flag.
- **500 ms Watchdog:** A `50,000,000`-cycle inter-byte watchdog asserts `rx_timeout` to return `bced_fsm` to `IDLE` if a transfer stalls in `RD_SOURCE` or after Byte 0 arrives in `RD_SNK_CORRUPT`.

---

## Simulation & Testbenches

- **`tb_bced_fsm.sv`** — Verifies all 7 FSM states, `entered` single-cycle control pulses, header validation, and `rx_timeout` recovery (waveform: `BCED_FSM WAVEFORM.png`).
- **`tb_uart_tx_rx.sv`** — Verifies 115,200-baud serial framing, start-bit midpoint sampling, and loopback integrity (waveform: `UARTtbWaveform.png`).

---

## Vivado Verification Summary (Vivado 2024.1)

- **Integrated Build (Parity + 16× Parallel Cyclic Hamming `(7,4)`, Dec 9, 2026):**
  - **Utilization (Synthesized):** **878** Slice LUTs (**1.38%** of 63,400) | **1,528** Slice Registers/FFs (**1.21%** of 126,800) | 0 BRAM | 0 DSPs
  - **Timing Closure (Routed @ 100 MHz):** **+3.613 ns** WNS | **+0.104 ns** WHS | **+4.500 ns** WPWS | **0** failing endpoints across 2,759 endpoints
- **Baseline Snapshot (`BCED_Utilization.txt`, `BCED_Power.txt`, `BCED_Noise.txt`, Nov 19, 2026):**
  - **Power:** **0.111 W** total on-chip power (`0.097 W` static, `0.014 W` dynamic)
  - **SSN:** **PASS** across all 20 active LVCMOS33 output pins (minimum remaining margin: 63.6% on `seg[3]`)

---

## Building & Programming Quad-SPI Flash (`S25FL128S`)

The Nexys A7-100T boots standalone from its onboard 16 MB Spansion **S25FL128S** Quad-SPI flash without requiring Vivado at runtime.

1. **XDC & Bitstream Settings:** `Nexys-A7-100T-Master.xdc` includes:
   ```tcl
   set_property CONFIG_VOLTAGE 3.3 [current_design]
   set_property CFGBVS VCCO [current_design]
   set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
   set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
   set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
   ```
   Ensure `-bin_file` is enabled under **Project Settings -> Bitstream** before running **Generate Bitstream**.
2. **Generate `.mcs` Image:** In Vivado, open **Tools -> Generate Memory Configuration File** with Format `MCS`, Interface `SPIx4`, Size `16 MB`, Memory Part `s25fl128sxxxxxx0-spi-x1_x2_x4`, and input `bced_top.bit` (from `0x00000000`).
3. **Program Flash (Hardware Manager):**
   - If Vivado auto-detects `28f00am29ew-bpi-x16`, right-click and **Remove Configuration Memory Device**.
   - Click **Add Configuration Memory Device**, select `s25fl128sxxxxxx0-spi-x1_x2_x4`, and program `../bitstreams/bced_top_v1.mcs` (Erase, Program, Verify enabled).
4. **Standalone Boot:** Set jumper **`JP1`** on the Nexys A7-100T to **`QSPI`** and power-cycle the board. The `DONE` LED illuminates and the 7-segment display initializes to `00` (`IDLE`, Scheme `0`).

> **Note:** After any RTL or constraint edit, regenerate both the bitstream and `.mcs` image and reprogram the flash. Standard JTAG programming only writes to volatile SRAM and is lost on power-down.

