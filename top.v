module top #(
    parameter integer CLK_HZ = 50_000_000,
    parameter integer BAUD_RATE = 9600
) (
    input        clk,
    input        reset_n,
    input        flap_n,
    input        uart_rx,
    output       uart_tx,
    output [7:0] leds,
    output [3:0] vga_r,
    output [3:0] vga_g,
    output [3:0] vga_b,
    output       vga_hs,
    output       vga_vs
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
    wire port_read_valid;
    wire [3:0] port_read_address;
    wire video_write_valid;
    wire [3:0] video_write_address;
    wire [7:0] video_write_data;
    reg flap_meta;
    reg flap_sync;
    reg flap_previous;
    reg flap_pending;
    wire [7:0] port_read_data = {8{port_read_address == 4'd0 && flap_pending}};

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
        .out_valid(out_valid), .out_data(out_data),
        .port_read_valid(port_read_valid), .port_read_address(port_read_address),
        .port_read_data(port_read_data), .video_write_valid(video_write_valid),
        .video_write_address(video_write_address), .video_write_data(video_write_data)
    );

    // KEY1 is debounced on the board. Synchronize it and retain a press until read.
    always @(posedge clk) begin
        if (reset) begin
            flap_meta <= 1'b1;
            flap_sync <= 1'b1;
            flap_previous <= 1'b1;
            flap_pending <= 1'b0;
        end else begin
            flap_meta <= flap_n;
            flap_sync <= flap_meta;
            flap_previous <= flap_sync;
            if (flap_previous && !flap_sync)
                flap_pending <= 1'b1;
            else if (port_read_valid && port_read_address == 4'd0)
                flap_pending <= 1'b0;
        end
    end

    vga #(.CLK_HZ(CLK_HZ)) display (
        .clk(clk), .reset(reset), .write_valid(video_write_valid),
        .write_address(video_write_address), .write_data(video_write_data),
        .red(vga_r), .green(vga_g), .blue(vga_b), .hsync(vga_hs), .vsync(vga_vs)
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
