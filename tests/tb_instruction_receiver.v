`timescale 1ns/1ps

module tb_instruction_receiver;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg reset = 1'b1;
    reg [7:0] byte_data = 8'h00;
    reg byte_valid = 1'b0;
    reg framing_error = 1'b0;
    wire [15:0] instruction;
    wire instruction_valid;

    instruction_receiver dut (
        .clk(clk), .reset(reset), .byte_data(byte_data), .byte_valid(byte_valid),
        .framing_error(framing_error), .instruction(instruction),
        .instruction_valid(instruction_valid)
    );
    `include "checks.vh"

    task send_byte;
        input [7:0] data;
        input expected_valid;
        input [15:0] expected_word;
        begin
            byte_data = data;
            byte_valid = 1'b1;
            @(negedge clk);
            check(instruction_valid == expected_valid, "incorrect instruction-valid timing");
            if (expected_valid)
                check(instruction == expected_word, "incorrect assembled instruction");
        end
    endtask

    initial begin
        @(negedge clk);
        reset = 1'b0;
        send_byte(8'h12, 0, 0);
        byte_valid = 1'b0;
        repeat (3) @(negedge clk);
        check(instruction_valid == 0, "idle cycle produced a valid instruction");
        send_byte(8'h34, 1, 16'h1234);
        send_byte(8'h56, 0, 0);
        send_byte(8'h78, 1, 16'h5678);
        send_byte(8'h9A, 0, 0);

        byte_valid = 1'b0;
        framing_error = 1'b1;
        @(negedge clk);
        framing_error = 1'b0;
        send_byte(8'hBC, 0, 0);
        send_byte(8'hDE, 1, 16'hBCDE);

        send_byte(8'hFF, 0, 0);
        byte_valid = 1'b0;
        reset = 1'b1;
        @(negedge clk);
        check(instruction_valid == 0 && instruction == 0, "receiver reset failed");
        reset = 1'b0;
        send_byte(8'h00, 0, 0);
        send_byte(8'h01, 1, 16'h0001);
        byte_valid = 1'b0;
        @(negedge clk);
        check(instruction_valid == 0, "valid pulse lasted more than one clock");
        $display("PASS tb_instruction_receiver");
        $finish;
    end
endmodule
