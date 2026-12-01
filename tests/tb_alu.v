`timescale 1ns/1ps

module tb_alu;
    reg [3:0] opcode;
    reg [7:0] a;
    reg [7:0] b;
    wire [7:0] result;

    alu dut (.opcode(opcode), .a(a), .b(b), .result(result));
    `include "checks.vh"

    task expect_result;
        input [3:0] op;
        input [7:0] expected;
        begin
            opcode = op;
            #1;
            check(result == expected, "incorrect ALU result");
        end
    endtask

    initial begin
        a = 8'hF0;
        b = 8'h35;
        expect_result(4'h2, 8'h25);
        expect_result(4'h4, 8'h30);
        expect_result(4'h5, 8'hF5);
        expect_result(4'h6, 8'hC5);
        expect_result(4'h7, 8'h0F);
        expect_result(4'h8, 8'hF0);
        expect_result(4'hF, 8'h00);
        a = 8'h00;
        b = 8'h01;
        expect_result(4'h3, 8'hFF);
        $display("PASS tb_alu");
        $finish;
    end
endmodule
