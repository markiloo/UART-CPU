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
    "IN": 0xA,
    "VOUT": 0xB,
}
OPERAND_COUNTS = {"NOP": 0, "LDI": 2, "NOT": 2, "MOV": 2, "OUT": 1, "IN": 2, "VOUT": 2}

# Game positions use the same 4-pixel cells as the VGA renderer.
PLAYER_X, PLAYER_SIZE, SCREEN_HEIGHT = 30, 5, 120
OBSTACLE_WIDTH, GAP_HEIGHT = 12, 40
OBSTACLE_START = 160 + OBSTACLE_WIDTH
GAP_TOPS = (30, 43, 53)
GAME_STEP_SECONDS = 0.05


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


def io_port(token):
    value = immediate(token)
    if value > 15:
        raise ValueError(f"I/O port must be in the range 0 through 15, got {value}")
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
            elif mnemonic == "IN":
                word |= register(operands[0]) << 8 | io_port(operands[1])
            elif mnemonic == "VOUT":
                word |= io_port(operands[0]) << 8 | register(operands[1]) << 4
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


def exchange_batch(port, words):
    # The FPGA accepts consecutive instructions and emits OUT replies in order.
    payload = b"".join(word.to_bytes(2, "big") for word in words)
    if port.write(payload) != len(payload):
        raise OSError("game: incomplete serial write")
    reply_count = sum(word >> 12 == OPCODES["OUT"] for word in words)
    reply = port.read(reply_count) if reply_count else b""
    if len(reply) != reply_count:
        raise TimeoutError("game: timed out waiting for OUT")
    return reply


def game_collision(player_y, obstacle_x, gap_y):
    if player_y + PLAYER_SIZE > SCREEN_HEIGHT:
        return True  # Negative Y wraps to a large unsigned byte in the CPU.
    obstacle_left = obstacle_x - OBSTACLE_WIDTH
    overlaps = PLAYER_X < obstacle_x and obstacle_left < PLAYER_X + PLAYER_SIZE
    return overlaps and (player_y < gap_y or player_y + PLAYER_SIZE > gap_y + GAP_HEIGHT)


def play_game(port, step):
    draw = assemble("VOUT 0, R1\nVOUT 1, R3\nVOUT 3, R0")
    obstacles = [assemble(f"LDI R3, {OBSTACLE_START}\nLDI R9, {gap}\nVOUT 2, R9")
                 for gap in GAP_TOPS]
    setup = assemble("LDI R1, 56\nLDI R2, 0xFA\nLDI R5, 1\nLDI R6, 0xFA\nLDI R7, 2")
    start = setup + obstacles[0] + draw
    poll_button = assemble("IN R4, 0\nOUT R4")

    exchange_batch(port, start)
    print("Press KEY1 to start. Press Ctrl+C to quit.", flush=True)
    playing = False
    gap_index = 0
    while True:
        tick_start = time.monotonic()
        if not playing:
            if exchange_batch(port, poll_button)[0]:
                gap_index = 0
                exchange_batch(port, start)
                playing = True
        else:
            player_y, obstacle_x = exchange_batch(port, step)
            if game_collision(player_y, obstacle_x, GAP_TOPS[gap_index]):
                print("Collision. Press KEY1 to restart.", flush=True)
                playing = False
            else:
                scene = draw
                if obstacle_x == 0:
                    gap_index = (gap_index + 1) % len(GAP_TOPS)
                    scene = obstacles[gap_index] + draw
                exchange_batch(port, scene)

        remaining = GAME_STEP_SECONDS - (time.monotonic() - tick_start)
        if remaining > 0:
            time.sleep(remaining)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("assembly", type=Path)
    parser.add_argument("--port", help="serial port (for example, COM4)")
    parser.add_argument("--baud", type=int, default=9600)
    parser.add_argument("--timeout", type=float, default=1.0, help="seconds")
    parser.add_argument("--assemble-only", action="store_true")
    parser.add_argument("--loop", action="store_true", help="repeat until Ctrl+C")
    parser.add_argument("--play", action="store_true", help="run the streamed VGA game")
    parser.add_argument(
        "--delay", type=float,
        help="seconds to hold each OUT frame (default: 0.12 in loop mode, 0 otherwise)",
    )
    args = parser.parse_args(argv)
    if not (args.port or args.assemble_only):
        parser.error("--port is required to send instructions")
    if args.play and (args.assemble_only or args.loop or args.delay is not None):
        parser.error("--play cannot be combined with --assemble-only, --loop, or --delay")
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
        if args.play and sum(word >> 12 == OPCODES["OUT"] for word in words) != 2:
            raise ValueError("game step must output player Y followed by obstacle X")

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
            if args.play:
                play_game(port, words)
                return 0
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
