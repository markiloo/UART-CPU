# How the DE10-Lite UART CPU works

This project builds a small CPU in Verilog-2001 and runs it on the DE10-Lite's MAX 10 FPGA. You write assembly on the PC, and Python translates each line into a 16-bit instruction and sends it over UART. The FPGA executes the instruction using sixteen 8-bit registers. An `OUT` instruction shows a register's value on the red LEDs and sends the same byte back to the PC.

```mermaid
flowchart LR
    ASM["Assembly file"] --> PC["Python assembler and sender"]
    PC --> RX["UART RX"]
    RX --> WORD["Pair bytes into a 16-bit instruction"]
    WORD --> CPU["CPU core: decoder, registers, ALU"]
    CPU -->|"OUT"| BUFFER["Output byte"]
    BUFFER --> LEDS["Red LEDs"]
    BUFFER --> TX["UART TX"]
    TX --> PC
```

## Verilog modules

| Module | Purpose |
| --- | --- |
| [`top`](top.v) | Connects the CPU and UART to the board clock and reset. Buffers each `OUT` byte for transmission and drives the eight red LEDs with the last output value. |
| [`uart_rx`](uart_rx.v) | Samples the incoming serial signal, converts each UART frame into an 8-bit byte, and reports an invalid stop bit. |
| [`instruction_receiver`](instruction_receiver.v) | Combines two received bytes into a 16-bit instruction, high byte first, and signals when the word is ready. |
| [`cpu_core`](cpu_core.v) | Executes each valid instruction by routing operands through the register file and ALU, writing a result or immediate to a register, or sending a register value to `OUT`. |
| [`control_unit`](control_unit.v) | Decodes the opcode into signals that enable a register write, select an immediate, or request output. |
| [`register_file`](register_file.v) | Stores sixteen 8-bit registers, provides two combinational read ports and one clocked write port, and clears all registers on reset. |
| [`alu`](alu.v) | Computes 8-bit add, subtract, AND, OR, XOR, and NOT results. It also passes one operand through for `MOV`. |
| [`uart_tx`](uart_tx.v) | Sends an `OUT` byte as a UART frame and signals when the transmitter is busy. |

## What happens to one instruction

1. **Python assembles the line.** [uart_cpu.py](uart_cpu.py) validates the source and turns a line such as `ADD R3, R1, R2` into the word `0x2312`. It sends the high byte `0x23` first, then the low byte `0x12`.
2. **The FPGA receives each UART byte.** [uart_rx.v](uart_rx.v) passes the external RX signal through two flip-flops so the receiver can sample it in the FPGA clock domain. It checks the start bit, samples the eight data bits near their centers, then checks the stop bit. UART sends the least significant bit first *within each byte*. The CPU protocol sends the most significant *byte* first.
3. **The FPGA assembles the instruction.** [instruction_receiver.v](instruction_receiver.v) saves the first byte and joins it with the next one. It raises `instruction_valid` for one system-clock cycle. A bad stop bit discards the partial instruction.
4. **The CPU executes the word.** [control_unit.v](control_unit.v) decodes the opcode. [register_file.v](register_file.v) makes both source register values available as soon as their addresses are selected. [alu.v](alu.v) computes the result. [cpu_core.v](cpu_core.v) selects either the ALU result or the immediate byte and writes it to the destination register on the rising clock edge that consumes `instruction_valid`.
5. **An `OUT` updates the display and sends a reply.** [top.v](top.v) captures the selected source register in an output buffer. The buffer directly drives `LEDR0` through `LEDR7`, and [uart_tx.v](uart_tx.v) takes the byte when it is ready. The LEDs keep the captured value after TX finishes. Python reads one raw byte for each `OUT` and prints it in decimal and hex.

### What single-cycle means

The decoder, register reads, and ALU work as combinational logic, so the result is ready for the next rising edge. That edge commits the register write or captures the output byte. The one-cycle valid pulse makes each assembled instruction execute once. The PC supplies instructions in order, so this CPU uses a streamed input with no instruction memory, program counter, or pipeline.

All FPGA logic uses the same external system clock. The `CLK_HZ` and `BAUD_RATE` parameters determine how many system clock cycles the UART counts for each bit. At the defaults of **50 MHz** and **9600 baud**, a system clock cycle is **20 ns** and a UART bit spans about **5,208 system clock cycles**. A UART byte uses one start bit, eight data bits, and one stop bit (8N1). Each two-byte instruction therefore takes about **2.08 ms on the wire**, with a theoretical maximum of **480 instructions per second** before host delays. An `OUT` reply takes one UART frame.

## Instruction format and operations

| Specification | Width | Details |
| --- | --- | --- |
| Data word | 8 bits | Each register holds one byte. Arithmetic keeps the low eight bits, so `255 + 1` becomes `0` and `0 - 1` becomes `255`. |
| Register address | 4 bits | Selects one of sixteen writable registers, `R0` through `R15`. |
| Instruction word | 16 bits | Arrives over UART as two bytes. |
| Memory address | None | The core has no addressable RAM. |

| Instruction form | Bits 15–12 | Bits 11–8 | Bits 7–4 | Bits 3–0 |
| --- | --- | --- | --- | --- |
| Register | Opcode | Destination `Rd` | Source `Rs1` | Source `Rs2` |
| Immediate | Opcode | Destination `Rd` | High four bits of immediate | Low four bits of immediate |

| Opcode | Assembly | Effect |
| --- | --- | --- |
| `0x0` | `NOP` | Leave the CPU state alone |
| `0x1` | `LDI Rd, imm` | Store the immediate byte in `Rd` |
| `0x2` | `ADD Rd, Rs1, Rs2` | Store `Rs1 + Rs2` in `Rd` |
| `0x3` | `SUB Rd, Rs1, Rs2` | Store `Rs1 - Rs2` in `Rd` |
| `0x4` | `AND Rd, Rs1, Rs2` | Store the bitwise AND in `Rd` |
| `0x5` | `OR Rd, Rs1, Rs2` | Store the bitwise OR in `Rd` |
| `0x6` | `XOR Rd, Rs1, Rs2` | Store the bitwise XOR in `Rd` |
| `0x7` | `NOT Rd, Rs1` | Invert the eight bits of `Rs1` and store the result in `Rd` |
| `0x8` | `MOV Rd, Rs1` | Copy `Rs1` into `Rd` |
| `0x9` | `OUT Rs1` | Display and transmit the byte in `Rs1` |

The assembler fills unused fields with zero. For example, `OUT` uses the first source field and has no destination register. Reserved opcodes `0xA` through `0xF` behave like `NOP` in the FPGA.

## How the assembler works

| Step | What happens | Example |
| --- | --- | --- |
| Read the source | Python skips blank lines, strips comments beginning with `#` or `;`, and treats mnemonics and register names as case-insensitive. | `ldi r4, 0x2a # load 42` becomes `LDI R4, 0X2A` after trimming and converting to uppercase. |
| Check the operands | The assembler checks the mnemonic, operand count, register names (`R0`–`R15`), and immediate range (`0`–`255` in decimal or hex). Errors include the source line number. | `LDI` accepts a destination register and an immediate. `0x2A` is decimal 42. |
| Encode the word | The assembler looks up the opcode and places it and the operands in their instruction fields. | Opcode `0x1` goes in bits 15–12, `R4` goes in bits 11–8, and `0x2A` goes in bits 7–0, giving `0x142A`. |
| Print or send the bytes | With `--assemble-only`, Python prints the bytes in hex. With `--port`, it sends them over UART, high byte first. | The byte order is `14 2A`. |
| Rebuild the word on the FPGA | After UART reception, `instruction_receiver` combines the two bytes and pulses `instruction_valid` for one clock cycle so the CPU executes the word. | The receiver rebuilds `0x142A`, and the CPU writes `0x2A` to `R4`. |

[Python assembler](uart_cpu.py) · [FPGA instruction receiver](instruction_receiver.v)

## Walk through the demo

[demo.asm](demo.asm) adds five and three and shows the result.

| Assembly | Instruction word | Bytes sent | What changes |
| --- | --- | --- | --- |
| `LDI R1, 5` | `0x1105` | `11 05` | `R1 = 5` |
| `LDI R2, 3` | `0x1203` | `12 03` | `R2 = 3` |
| `ADD R3, R1, R2` | `0x2312` | `23 12` | `R3 = 8` |
| `OUT R3` | `0x9030` | `90 30` | UART replies with `0x08` and `LEDR3` lights |

The four hex digits of `0x2312` are the opcode `2` for `ADD`, destination `3`, then source registers `1` and `2`. The result `0x08` is binary `0000 1000`. Since `LEDR0` represents bit 0, only `LEDR3` lights. Changing `R3` afterward leaves the light pattern in place until the next `OUT` or reset.

[led_light.asm](led_light.asm) uses the same idea for 32 frames. Each pair of lines loads an LED bit mask into `R1` and displays it with `OUT R1`. A mask of `0x07` lights LEDs 0, 1, and 2, and `0xE0` lights LEDs 5, 6, and 7. Python's `--loop` option repeats the instructions and pauses after each reply so you can see the pattern.

## Run it on the board

The **USB-Blaster** configures the FPGA through JTAG. The **USB serial adapter or ESP32 bridge** carries the assembly instructions and replies. The DE10-Lite uses Arduino `D0/RX` for incoming bytes, `D1/TX` for outgoing bytes, and a shared ground. The [README](README.md) has the wiring table. [cpu.qsf](cpu.qsf) maps the signals to physical pins, and [cpu.sdc](cpu.sdc) defines the 50 MHz timing constraint.

With the FPGA configured and the UART link idle, press and release **KEY0**. This clears the registers, LED value, and any partial instruction or pending reply. Run these commands from the workspace, using your adapter's COM port if it changes.

```powershell
python uart_cpu.py demo.asm --assemble-only
python uart_cpu.py demo.asm --port COM3
python uart_cpu.py led_light.asm --port COM3 --loop
```

The first command prints `11 05 12 03 23 12 90 30`. The second prints `8 (0x08)`. The last command repeats the LED animation until **Ctrl+C**. The default loop delay is 0.12 seconds per frame. Add `--delay 0.20` for a slower animation.

### What is saved on the FPGA

Quartus builds the Verilog hardware design from [cpu.qpf](cpu.qpf). A `.sof` loads the design for the current power session. Programming the configuration flash with the `.pof` allows the board to load the CPU design at power-up. The assembly files stay on the PC. The PC sends them again whenever you run the Python script, and a reset clears the values they wrote into the CPU registers. [MAX 10 configuration guide](https://www.intel.com/programmable/technical-pdfs/683105.pdf#page=31)

## Verify it in simulation

[tests/tb_top.v](tests/tb_top.v) sends the demo over a simulated UART wire, decodes the reply, and checks that the LEDs show `0x08`. The other Verilog testbenches cover decoding, register reads and writes, arithmetic wraparound, UART framing, and reset. The Python tests check instruction encoding, serial replies, and loop behavior.

```powershell
powershell -ExecutionPolicy Bypass -File tests/run_questa.ps1
python -m unittest discover -s tests -v
```
