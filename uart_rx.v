module uart_rx #(
    parameter integer CLKS_PER_BIT = 5208
) (
    input            clk,
    input            reset,
    input            rx,
    output reg [7:0] byte_data,
    output reg       byte_valid,
    output reg       framing_error
);
    localparam [2:0] IDLE = 3'd0, START = 3'd1, DATA = 3'd2,
                     STOP = 3'd3, WAIT_HIGH = 3'd4;

    reg rx_meta;
    reg rx_sync;
    reg [2:0] state;
    reg [2:0] bit_index;
    reg [7:0] shift_data;
    integer clocks_left;

    always @(posedge clk) begin
        if (reset) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end else begin
            rx_meta <= rx;
            rx_sync <= rx_meta;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            state <= IDLE;
            bit_index <= 3'd0;
            clocks_left <= 0;
            shift_data <= 8'h00;
            byte_data <= 8'h00;
            byte_valid <= 1'b0;
            framing_error <= 1'b0;
        end else begin
            byte_valid <= 1'b0;
            framing_error <= 1'b0;

            case (state)
                IDLE: begin
                    if (!rx_sync) begin
                        clocks_left <= CLKS_PER_BIT / 2 - 1;
                        state <= START;
                    end
                end
                START: begin
                    if (clocks_left != 0) begin
                        clocks_left <= clocks_left - 1;
                    end else if (!rx_sync) begin
                        clocks_left <= CLKS_PER_BIT - 1;
                        bit_index <= 3'd0;
                        state <= DATA;
                    end else begin
                        state <= IDLE;
                    end
                end
                DATA: begin
                    if (clocks_left != 0) begin
                        clocks_left <= clocks_left - 1;
                    end else begin
                        shift_data <= {rx_sync, shift_data[7:1]};
                        clocks_left <= CLKS_PER_BIT - 1;
                        bit_index <= bit_index + 1'b1;
                        if (bit_index == 3'd7)
                            state <= STOP;
                    end
                end
                STOP: begin
                    if (clocks_left != 0) begin
                        clocks_left <= clocks_left - 1;
                    end else if (rx_sync) begin
                        byte_data <= shift_data;
                        byte_valid <= 1'b1;
                        state <= IDLE;
                    end else begin
                        framing_error <= 1'b1;
                        state <= WAIT_HIGH;
                    end
                end
                WAIT_HIGH: begin
                    if (rx_sync)
                        state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
