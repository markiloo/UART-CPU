"""Assemble a UART CPU program and optionally run it on the FPGA."""

import argparse
from itertools import cycle
import math
from pathlib import Path
import re
import sys
import time


OPCODES = {
    "NOP": 0x0,
    "LDI": 0x1,
    "ADD": 0x2,
    "SUB": 0x3,
    "AND": 0x4,
    "OR": 0x5,
    "XOR": 0x6,
    "NOT": 0x7,
    "MOV": 0x8,
    "OUT": 0x9,
}
OPERAND_COUNTS = {"NOP": 0, "LDI": 2, "NOT": 2, "MOV": 2, "OUT": 1}


def register(token):
    if not re.fullmatch(r"R(?:[0-9]|1[0-5])", token):
        raise ValueError(f"expected register R0 through R15, got {token!r}")
    return int(token[1:])


def immediate(token):
    if re.fullmatch(r"0X[0-9A-F]+", token):
        value = int(token, 16)
    elif re.fullmatch(r"[0-9]+", token):
        value = int(token, 10)
    else:
        raise ValueError(f"expected a decimal or hex immediate, got {token!r}")
    if value > 255:
        raise ValueError(f"immediate must be in the range 0 through 255, got {value}")
    return value


def assemble(source):
    words = []
    for line_number, line in enumerate(source.splitlines(), start=1):
        line = re.split(r"[#;]", line, maxsplit=1)[0].strip().upper()
        if not line:
            continue
        mnemonic, *tail = line.split(maxsplit=1)
        operands = [operand.strip() for operand in tail[0].split(",")] if tail else []
        try:
            if mnemonic not in OPCODES:
                raise ValueError(f"unknown instruction {mnemonic!r}")
            expected = OPERAND_COUNTS.get(mnemonic, 3)
            if len(operands) != expected:
                raise ValueError(f"{mnemonic} expects {expected} operand(s)")

            word = OPCODES[mnemonic] << 12
            if mnemonic == "OUT":
                word |= register(operands[0]) << 4
            elif mnemonic == "LDI":
                word |= register(operands[0]) << 8 | immediate(operands[1])
            elif mnemonic != "NOP":
                word |= register(operands[0]) << 8 | register(operands[1]) << 4
                if expected == 3:
                    word |= register(operands[2])
        except ValueError as error:
            raise ValueError(f"line {line_number}: {error}") from error
        words.append(word)
    return words


def run_program(port, words):
    for index, word in enumerate(words, start=1):
        if port.write(word.to_bytes(2, "big")) != 2:
            raise OSError(f"instruction {index}: incomplete serial write")
        if word >> 12 == OPCODES["OUT"]:
            response = port.read(1)
            if not response:
                raise TimeoutError(f"instruction {index}: timed out waiting for OUT")
            yield response[0]


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("assembly", type=Path)
    parser.add_argument("--port", help="serial port (for example, COM4)")
    parser.add_argument("--baud", type=int, default=9600)
    parser.add_argument("--timeout", type=float, default=1.0, help="seconds")
    parser.add_argument("--assemble-only", action="store_true")
    parser.add_argument("--loop", action="store_true", help="repeat until Ctrl+C")
    parser.add_argument(
        "--delay", type=float,
        help="seconds to hold each OUT frame (default: 0.12 in loop mode, 0 otherwise)",
    )
    args = parser.parse_args(argv)
    if not (args.port or args.assemble_only):
        parser.error("--port is required to send instructions")
    if args.baud <= 0 or not math.isfinite(args.timeout) or args.timeout <= 0:
        parser.error("--baud and --timeout must be positive and finite")
    if args.delay is not None and (not math.isfinite(args.delay) or args.delay < 0):
        parser.error("--delay must be nonnegative and finite")
    frame_delay = args.delay
    if frame_delay is None:
        frame_delay = 0.12 if args.loop else 0.0

    try:
        words = assemble(args.assembly.read_text(encoding="utf-8-sig"))
        if args.assemble_only:
            print(" ".join(f"{word >> 8:02X} {word & 0xff:02X}" for word in words))
            return 0
        if args.loop and not words:
            raise ValueError("loop requires at least one instruction")

        try:
            import serial
        except ImportError:
            raise OSError("PySerial is required. Install it with python -m pip install pyserial.")

        with serial.Serial(
            port=args.port,
            baudrate=args.baud,
            bytesize=serial.EIGHTBITS,
            parity=serial.PARITY_NONE,
            stopbits=serial.STOPBITS_ONE,
            timeout=args.timeout,
            write_timeout=args.timeout,
            xonxoff=False,
            rtscts=False,
            dsrdtr=False,
        ) as port:
            port.reset_input_buffer()
            instructions = cycle(words) if args.loop else words
            for value in run_program(port, instructions):
                print(f"{value} (0x{value:02X})", flush=True)
                if frame_delay:
                    time.sleep(frame_delay)
    except KeyboardInterrupt:
        return 0
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
