import contextlib
import io
from pathlib import Path
import unittest
from unittest.mock import Mock, call, patch

import uart_cpu


ROOT = Path(__file__).resolve().parents[1]


class UartCpuTests(unittest.TestCase):
    def test_assemble_all_opcodes(self):
        source = """
            nop
            ldi r15, 0xff ; load a byte
            ADD R3, R1, R2
            SUB R3, R1, R2
            AND R3, R1, R2
            OR R3, R1, R2
            XOR R3, R1, R2
            NOT R0, R15
            MOV R4, R0
            OUT R4 # result
            IN R15, 0xf
            VOUT 3, R1
        """
        self.assertEqual(
            uart_cpu.assemble(source),
            [0x0000, 0x1FFF, 0x2312, 0x3312, 0x4312, 0x5312, 0x6312,
             0x70F0, 0x8400, 0x9040, 0xAF0F, 0xB310],
        )

    def test_reject_assembly_errors_with_line_number(self):
        for invalid in (
            "NOPE", "OUT R16", "LDI R0, 256", "LDI R0, -1", "LDI R0, 0xZZ",
            "ADD R0, R1", "ADD R0 R1 R2", "MOV R0,", "NOP R0",
            "IN R0, 16", "VOUT 0x10, R0", "VOUT 0, R16",
        ):
            with self.subTest(invalid=invalid):
                with self.assertRaisesRegex(ValueError, "^line 2:"):
                    uart_cpu.assemble("NOP\n" + invalid)

    def test_demo_output_and_port_configuration(self):
        port = Mock()
        port.write.return_value = 2
        port.read.return_value = b"\x08"
        stream = io.StringIO()
        with patch("serial.Serial") as serial_open, contextlib.redirect_stdout(stream):
            serial_open.return_value.__enter__.return_value = port
            result = uart_cpu.main([str(ROOT / "demo.asm"), "--port", "COM42"])

        self.assertEqual(result, 0)
        self.assertEqual(stream.getvalue(), "8 (0x08)\n")
        serial_open.assert_called_once_with(
            port="COM42", baudrate=9600, bytesize=8, parity="N", stopbits=1,
            timeout=1.0, write_timeout=1.0, xonxoff=False, rtscts=False, dsrdtr=False,
        )
        self.assertEqual(port.mock_calls, [
            call.reset_input_buffer(),
            call.write(b"\x11\x05"), call.write(b"\x12\x03"),
            call.write(b"\x23\x12"), call.write(b"\x90\x30"), call.read(1),
        ])

    def test_each_out_is_read_before_the_next_instruction(self):
        port = Mock()
        port.write.return_value = 2
        port.read.side_effect = [b"\x00", b"\xff"]
        self.assertEqual(list(uart_cpu.run_program(port, [0x9000, 0x90F0])), [0, 255])
        self.assertEqual(port.mock_calls, [
            call.write(b"\x90\x00"), call.read(1),
            call.write(b"\x90\xf0"), call.read(1),
        ])

    def test_loop_repeats_and_delays_after_each_out(self):
        port = Mock()
        port.write.return_value = 2
        port.read.return_value = b"\x08"
        stream = io.StringIO()
        with patch("serial.Serial") as serial_open, contextlib.redirect_stdout(stream):
            serial_open.return_value.__enter__.return_value = port
            with patch("uart_cpu.time.sleep", side_effect=[None, KeyboardInterrupt]) as sleep:
                result = uart_cpu.main([str(ROOT / "demo.asm"), "--port", "COM42", "--loop"])

        self.assertEqual(result, 0)
        self.assertEqual(stream.getvalue(), "8 (0x08)\n" * 2)
        serial_open.assert_called_once()
        serial_open.return_value.__exit__.assert_called_once()
        port.reset_input_buffer.assert_called_once()
        self.assertEqual(port.write.call_args_list, [
            call(b"\x11\x05"), call(b"\x12\x03"), call(b"\x23\x12"), call(b"\x90\x30"),
        ] * 2)
        self.assertEqual(sleep.call_args_list, [call(0.12)] * 2)

    def test_custom_frame_delay_for_single_pass(self):
        port = Mock()
        port.write.return_value = 2
        port.read.return_value = b"\x08"
        with patch("serial.Serial") as serial_open, contextlib.redirect_stdout(io.StringIO()):
            serial_open.return_value.__enter__.return_value = port
            with patch("uart_cpu.time.sleep") as sleep:
                result = uart_cpu.main([str(ROOT / "demo.asm"), "--port", "COM42", "--delay", "0.25"])

        self.assertEqual(result, 0)
        port.read.assert_called_once_with(1)
        sleep.assert_called_once_with(0.25)

    def test_timeout_stops_before_next_send(self):
        port = Mock()
        port.write.return_value = 2
        port.read.return_value = b""
        with self.assertRaisesRegex(TimeoutError, "instruction 1"):
            list(uart_cpu.run_program(port, [0x9030, 0x0000]))
        port.write.assert_called_once_with(b"\x90\x30")

    def test_short_write_stops_before_read(self):
        port = Mock()
        port.write.return_value = 1
        with self.assertRaisesRegex(OSError, "incomplete serial write"):
            list(uart_cpu.run_program(port, [0x9030]))
        port.read.assert_not_called()

    def test_game_collision_matches_rectangle_edges(self):
        for player_y, obstacle_x, expected in (
            (30, 42, False), (65, 42, False), (29, 42, True), (66, 42, True),
            (29, 30, False), (29, 47, False), (29, 46, True),
            (115, 172, False), (116, 172, True), (255, 172, True),
        ):
            with self.subTest(player_y=player_y, obstacle_x=obstacle_x):
                self.assertEqual(uart_cpu.game_collision(player_y, obstacle_x, 30), expected)

    def test_game_waits_refreshes_freezes_and_restarts(self):
        port = Mock()
        port.write.side_effect = len
        port.read.side_effect = [
            b"\x00", b"\xff", b"\x38\xaa", b"\x38\x00", b"\x74\xac", b"\x00", b"\xff",
        ]
        stream = io.StringIO()
        with patch("serial.Serial") as serial_open, contextlib.redirect_stdout(stream):
            serial_open.return_value.__enter__.return_value = port
            with patch("uart_cpu.time.monotonic", return_value=0), patch(
                "uart_cpu.time.sleep", side_effect=[None] * 6 + [KeyboardInterrupt],
            ):
                result = uart_cpu.main([str(ROOT / "flap.asm"), "--port", "COM42", "--play"])

        self.assertEqual(result, 0)
        self.assertIn("Press KEY1 to start", stream.getvalue())
        self.assertIn("Collision. Press KEY1 to restart", stream.getvalue())
        draw = bytes.fromhex("B010 B130 B300")
        start = bytes.fromhex("1138 12FA 1501 16FA 1702 13AC 191E B290") + draw
        step = bytes.fromhex("A400 2225 6826 4884 6228 2112 3337 9010 9030")
        poll = bytes.fromhex("A400 9040")
        next_obstacle = bytes.fromhex("13AC 192B B290")
        self.assertEqual(
            port.write.call_args_list,
            [call(batch) for batch in (
                start, poll, poll, start, step, draw, step, next_obstacle + draw,
                step, poll, poll, start,
            )],
        )
        self.assertEqual(port.read.call_args_list, [call(size) for size in (1, 1, 2, 2, 2, 1, 1)])

    def test_game_batch_rejects_partial_reply(self):
        port = Mock()
        port.write.side_effect = len
        port.read.return_value = b"\x38"
        with self.assertRaisesRegex(TimeoutError, "game: timed out"):
            uart_cpu.exchange_batch(port, [0x9010, 0x9030])


if __name__ == "__main__":
    unittest.main()
