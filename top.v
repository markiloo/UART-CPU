module top #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD_RATE = 9600
) (
    input        clk,
    input        reset_n,
    input        uart_rx,
    output       uart_tx,
    output [7:0] leds
);
    localparam integer CLKS_PER_BIT = (CLK_HZ + BAUD_RATE / 2) / BAUD_RATE;

    reg reset_meta;
    reg reset_sync;
    wire reset = !reset_sync;

    wire [7:0] rx_data;
    wire rx_valid;
    wire framing_error;
    wire [15:0] instruction;
    wire instruction_valid;
    wire out_valid;
    wire [7:0] out_data;
    wire tx_busy;
    reg tx_pending;
    reg [7:0] tx_data;
    wire tx_accept = tx_pending && !tx_busy;

    // The queued byte retains the last OUT value after transmission.
    assign leds = tx_data;

    // Assert from the board button and release only on system-clock edges.
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            reset_meta <= 1'b0;
            reset_sync <= 1'b0;
        end else begin
            reset_meta <= 1'b1;
            reset_sync <= reset_meta;
        end
    end

    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) receiver (
        .clk(clk), .reset(reset), .rx(uart_rx),
        .byte_data(rx_data), .byte_valid(rx_valid), .framing_error(framing_error)
    );

    instruction_receiver assembler (
        .clk(clk), .reset(reset), .byte_data(rx_data), .byte_valid(rx_valid),
        .framing_error(framing_error),
        .instruction(instruction), .instruction_valid(instruction_valid)
    );

    cpu_core core (
        .clk(clk), .reset(reset),
        .instruction(instruction), .instruction_valid(instruction_valid),
        .out_valid(out_valid), .out_data(out_data)
    );

    // Instructions take two serial frames to arrive. TX takes one frame per OUT.
    always @(posedge clk) begin
        if (reset) begin
            tx_pending <= 1'b0;
            tx_data <= 8'h00;
        end else if (out_valid && (!tx_pending || tx_accept)) begin
            tx_pending <= 1'b1;
            tx_data <= out_data;
        end else if (tx_accept) begin
            tx_pending <= 1'b0;
        end
    end

    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) transmitter (
        .clk(clk), .reset(reset), .byte_data(tx_data), .byte_valid(tx_accept),
        .busy(tx_busy), .tx(uart_tx)
    );
endmodule
