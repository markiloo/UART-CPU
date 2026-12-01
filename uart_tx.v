module uart_tx #(
    parameter integer CLKS_PER_BIT = 5208
) (
    input        clk,
    input        reset,
    input  [7:0] byte_data,
    input        byte_valid,
    output reg   busy,
    output       tx
);
    reg [9:0] frame;
    reg [3:0] bit_index;
    integer clocks_left;

    assign tx = frame[0];

    always @(posedge clk) begin
        if (reset) begin
            frame <= 10'b1111111111;
            bit_index <= 4'd0;
            clocks_left <= 0;
            busy <= 1'b0;
        end else if (!busy) begin
            if (byte_valid) begin
                frame <= {1'b1, byte_data, 1'b0};
                bit_index <= 4'd0;
                clocks_left <= CLKS_PER_BIT - 1;
                busy <= 1'b1;
            end
        end else if (clocks_left != 0) begin
            clocks_left <= clocks_left - 1;
        end else if (bit_index == 4'd9) begin
            busy <= 1'b0;
        end else begin
            frame <= {1'b1, frame[9:1]};
            bit_index <= bit_index + 1'b1;
            clocks_left <= CLKS_PER_BIT - 1;
        end
    end
endmodule
