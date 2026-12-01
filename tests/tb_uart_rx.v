`timescale 1ns/1ps

module tb_uart_rx;
    localparam CLKS_PER_BIT = 16;
    localparam BIT_NS = 160;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg reset = 1'b1;
    reg rx = 1'b1;
    wire [7:0] byte_data;
    wire byte_valid;
    wire framing_error;
    integer bytes_seen = 0;
    integer errors_seen = 0;
    reg [7:0] received [0:3];
    reg previous_valid = 1'b0;
    reg previous_error = 1'b0;

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .clk(clk), .reset(reset), .rx(rx), .byte_data(byte_data),
        .byte_valid(byte_valid), .framing_error(framing_error)
    );
    `include "checks.vh"

    always @(posedge clk) begin
        if (!reset) begin
            check(!(byte_valid && previous_valid), "byte-valid lasted more than one clock");
            check(!(framing_error && previous_error), "framing error lasted more than one clock");
            check(!(byte_valid && framing_error), "bad frame produced a valid byte");
            if (byte_valid) begin
                received[bytes_seen] = byte_data;
                bytes_seen = bytes_seen + 1;
            end
            if (framing_error)
                errors_seen = errors_seen + 1;
        end
        previous_valid = byte_valid;
        previous_error = framing_error;
    end

    task send_frame;
        input [7:0] data;
        input stop_bit;
        input integer bit_ns;
        integer i;
        begin
            rx = 1'b0;
            #bit_ns;
            for (i = 0; i < 8; i = i + 1) begin
                rx = data[i];
                #bit_ns;
            end
            rx = stop_bit;
            #bit_ns;
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        reset = 1'b0;
        #13;
        rx = 1'b0;
        #(BIT_NS / 4);
        rx = 1'b1;
        #(BIT_NS * 12);
        check(bytes_seen == 0 && errors_seen == 0, "false start was accepted");

        send_frame(8'h00, 1, BIT_NS);
        send_frame(8'hA6, 1, BIT_NS);
        send_frame(8'hFF, 1, BIT_NS - 3);
        check(bytes_seen == 3, "back-to-back UART frames were missed");
        check(received[0] == 8'h00 && received[1] == 8'hA6 && received[2] == 8'hFF,
              "incorrect UART receive data or bit order");

        send_frame(8'h53, 0, BIT_NS);
        #(BIT_NS * 12);
        check(bytes_seen == 3 && errors_seen == 1, "bad stop bit or held-low break mishandled");
        rx = 1'b1;
        #BIT_NS;
        send_frame(8'h5A, 1, BIT_NS);
        check(bytes_seen == 4 && received[3] == 8'h5A, "receiver did not recover");

        rx = 1'b0;
        #(BIT_NS * 3);
        reset = 1'b1;
        rx = 1'b1;
        #(BIT_NS * 2);
        check(byte_data == 0 && !byte_valid && !framing_error, "receiver reset failed");
        reset = 1'b0;
        #(BIT_NS * 12);
        check(bytes_seen == 4 && errors_seen == 1, "aborted receive generated an event");
        $display("PASS tb_uart_rx");
        $finish;
    end
endmodule
