`timescale 1ns/1ps

module tb_register_file;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg reset = 1'b1;
    reg we = 1'b0;
    reg [3:0] wa = 4'd0;
    reg [7:0] wd = 8'h00;
    reg [3:0] ra = 4'd0;
    reg [3:0] rb = 4'd0;
    wire [7:0] qa;
    wire [7:0] qb;
    integer i;

    register_file dut (
        .clk(clk), .reset(reset), .write_enable(we), .write_address(wa), .write_data(wd),
        .read_address_a(ra), .read_address_b(rb), .read_data_a(qa), .read_data_b(qb)
    );
    `include "checks.vh"

    initial begin
        @(negedge clk);
        reset = 1'b0;
        we = 1'b1;
        for (i = 0; i < 16; i = i + 1) begin
            wa = i[3:0];
            wd = 8'hA0 + i[7:0];
            ra = wa;
            #1;
            check(qa == 0, "write became visible before active edge");
            @(negedge clk);
            check(qa == wd, "register write or read failed");
        end

        we = 1'b0;
        wa = 4'd0;
        wd = 8'hFF;
        @(negedge clk);
        ra = 4'd0;
        rb = 4'd15;
        #1;
        check(qa == 8'hA0 && qb == 8'hAF, "asynchronous read or write enable failed");
        @(negedge clk);
        we = 1'b1;
        reset = 1'b1;
        @(negedge clk);
        for (i = 0; i < 16; i = i + 1) begin
            ra = i[3:0];
            #1;
            check(qa == 0, "reset did not clear register");
        end
        $display("PASS tb_register_file");
        $finish;
    end
endmodule
