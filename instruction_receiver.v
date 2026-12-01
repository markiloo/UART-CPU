module instruction_receiver (
    input             clk,
    input             reset,
    input       [7:0] byte_data,
    input             byte_valid,
    input             framing_error,
    output reg [15:0] instruction,
    output reg        instruction_valid
);
    reg [7:0] high_byte;
    reg       have_high_byte;

    always @(posedge clk) begin
        if (reset) begin
            high_byte <= 8'h00;
            have_high_byte <= 1'b0;
            instruction <= 16'h0000;
            instruction_valid <= 1'b0;
        end else begin
            instruction_valid <= 1'b0;
            if (framing_error) begin
                have_high_byte <= 1'b0;
            end else if (byte_valid) begin
                if (have_high_byte) begin
                    instruction <= {high_byte, byte_data};
                    instruction_valid <= 1'b1;
                    have_high_byte <= 1'b0;
                end else begin
                    high_byte <= byte_data;
                    have_high_byte <= 1'b1;
                end
            end
        end
    end
endmodule
