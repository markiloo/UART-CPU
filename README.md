# UART CPU for the DE10-Lite

The CPU receives 16-bit instructions over UART and executes each instruction on
one rising edge of the system clock. It has sixteen 8-bit registers, all writable
and all cleared by reset. Arithmetic wraps at 8 bits.

## Run the demo on hardware

1. Open `cpu.qpf` in Quartus Prime Lite and compile the `cpu` revision. In Quartus
   Programmer, select the DE10-Lite USB-Blaster and program `output_files/cpu.sof`.
   The USB-Blaster connection programs the FPGA. Use a separate **3.3 V logic**
   USB-to-UART adapter to send instructions.
2. Connect the adapter as shown below. If the adapter is USB powered, leave its
   power lead disconnected. Identify the adapter's serial port on the PC,
   then press and release `KEY0` with the link idle.
3. From the project directory, install PySerial and run the demo. Substitute
   your adapter's port for `COM4`.

   ```powershell
   python -m pip install pyserial
   python uart_cpu.py demo.asm --port COM4
   ```

   The expected output is `8 (0x08)`, and only red LED `LEDR3` lights up.

| Circuit | DE10-Lite connection | FPGA pin |
| --- | --- | --- |
| System clock | Onboard 50 MHz `MAX10_CLK1_50` | `P11` |
| Active-low reset | Onboard `KEY0` | `B8` |
| Adapter TX → FPGA RX | Arduino D0/RX | `AB5` |
| Adapter RX ← FPGA TX | Arduino D1/TX | `AB6` |
| Adapter ground | Arduino GND | |
| Binary display, least significant bit first | Onboard `LEDR0` through `LEDR7` | `A8`, `A9`, `A10`, `B10`, `D13`, `C13`, `E14`, `D14` |

The clock and pin assignments are included in the Quartus project. For header
orientation, see Figure 3-19 of the
[Terasic DE10-Lite User Manual](https://www.mouser.com/datasheet/3/996/1/DE10-Lite_User_Manual.pdf).

## Play the LED animation

`led_light.asm` plays a bouncing trail followed by a center-out burst on
`LEDR0` through `LEDR7`. With the FPGA programmed, press `KEY0` and run:

```powershell
python uart_cpu.py led_light.asm --port COM3 --loop
```

Loop mode holds each frame for 0.12 seconds by default. Set `--delay 0.20`
for a slower animation. Press **Ctrl+C** to stop. The LEDs hold the last
frame until another `OUT` or a `KEY0` reset.

## Assembly and serial protocol

| Opcode | Assembly | Effect |
| --- | --- | --- |
| `0x0` | `NOP` | No operation |
| `0x1` | `LDI Rd, imm` | Write an immediate byte |
| `0x2` | `ADD Rd, Rs1, Rs2` | Add |
| `0x3` | `SUB Rd, Rs1, Rs2` | Subtract |
| `0x4` | `AND Rd, Rs1, Rs2` | Bitwise AND |
| `0x5` | `OR Rd, Rs1, Rs2` | Bitwise OR |
| `0x6` | `XOR Rd, Rs1, Rs2` | Bitwise XOR |
| `0x7` | `NOT Rd, Rs1` | Bitwise invert |
| `0x8` | `MOV Rd, Rs1` | Copy a register |
| `0x9` | `OUT Rs1` | Send one raw result byte and display it on the red LEDs |

The word contains the opcode in bits 15–12, the destination in bits 11–8, and
the sources in bits 7–4 and 3–0. For `LDI`, bits 7–0 hold the immediate.
The high byte goes on the wire first. UART uses 9600 baud by default, with eight
data bits, no parity, and one stop bit. The host reads one byte after each
`OUT` before continuing. A result uses one frame and a request uses two, so the
FPGA can also accept consecutive well-formed instructions at the configured
baud without losing output. The transmit buffer holds one reply while TX is
busy. The LEDs hold the last byte displayed by `OUT` until another `OUT` or
`KEY0` reset. If a transfer is interrupted or byte alignment is uncertain, allow the
line to idle, press `KEY0`, and restart the program.

Registers are written as `R0` through `R15`. Immediates can be decimal or hex,
from 0 through 255. Mnemonics and register names are case-insensitive. Use
`#` or `;` for comments. To see the demo's machine code without connecting a board,
run `python uart_cpu.py demo.asm --assemble-only`. It prints
`11 05 12 03 23 12 90 30`.

For another clock or baud, set `CLK_HZ` and `BAUD_RATE` in the top-level
instantiation or project. Match the host with `--baud`, and update the SDC
clock period if the board clock changes. Use at least 16 system clocks per UART
bit and choose a clock/baud ratio with small rounding error.

## Run the checks

With Questa's `vlib`, `vlog`, and `vsim` on PATH, run the eight benches and the
second integration run at 25 MHz and 1 Mbaud. Run the Python tests with PySerial
installed.

```powershell
powershell -ExecutionPolicy Bypass -File tests/run_questa.ps1
python -m unittest discover -s tests -v
```
