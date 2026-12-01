`timescale 1ns/1ps

module tb_uart_tx;
    localparam CLKS_PER_BIT = 16;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg reset = 1'b1;
    reg [7:0] byte_data = 8'h00;
    reg byte_valid = 1'b0;
    wire busy;
    wire tx;
    reg [9:0] expected_frame;
    integer bit_number;
    integer cycle_number;

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .clk(clk), .reset(reset), .byte_data(byte_data), .byte_valid(byte_valid),
        .busy(busy), .tx(tx)
    );
    `include "checks.vh"

    task start_byte;
        input [7:0] data;
        begin
            byte_data = data;
            byte_valid = 1'b1;
            @(negedge clk);
            byte_valid = 1'b0;
        end
    endtask

    initial begin
        @(negedge clk);
        check(!busy && tx, "UART TX did not reset to idle high");
        reset = 1'b0;
        start_byte(8'h96);
        expected_frame = {1'b1, 8'h96, 1'b0};
        for (bit_number = 0; bit_number < 10; bit_number = bit_number + 1) begin
            for (cycle_number = 0; cycle_number < CLKS_PER_BIT;
                 cycle_number = cycle_number + 1) begin
                check(busy && tx == expected_frame[bit_number], "incorrect TX bit or bit duration");
                // A one-clock request while busy must leave the active frame alone.
                byte_valid = (bit_number == 2 && cycle_number == 0);
                byte_data = 8'hFF;
                @(negedge clk);
            end
        end
        check(!busy && tx, "TX did not complete after the full stop bit");
        repeat (CLKS_PER_BIT * 2) @(negedge clk);
        check(!busy && tx, "request while busy was transmitted unexpectedly");

        start_byte(8'h00);
        check(busy && !tx, "second start request was not accepted");
        reset = 1'b1;
        @(negedge clk);
        check(!busy && tx, "reset did not cancel active UART transmission");
        reset = 1'b0;
        start_byte(8'hFF);
        check(busy && !tx, "transmitter did not accept a byte after reset");
        $display("PASS tb_uart_tx");
        $finish;
    end
endmodule
