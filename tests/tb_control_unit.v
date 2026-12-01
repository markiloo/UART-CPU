`timescale 1ns/1ps

module tb_control_unit;
    reg [3:0] opcode;
    wire register_write;
    wire use_immediate;
    wire output_request;
    integer i;

    control_unit dut (
        .opcode(opcode), .register_write(register_write),
        .use_immediate(use_immediate), .output_request(output_request)
    );
    `include "checks.vh"

    initial begin
        for (i = 0; i < 16; i = i + 1) begin
            opcode = i[3:0];
            #1;
            check(register_write == (i >= 1 && i <= 8), "incorrect register write decode");
            check(use_immediate == (i == 1), "incorrect immediate decode");
            check(output_request == (i == 9), "incorrect OUT decode");
        end
        $display("PASS tb_control_unit");
        $finish;
    end
endmodule
