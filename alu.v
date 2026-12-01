module alu (
    input      [3:0] opcode,
    input      [7:0] a,
    input      [7:0] b,
    output reg [7:0] result
);
    always @* begin
        case (opcode)
            4'h2: result = a + b;
            4'h3: result = a - b;
            4'h4: result = a & b;
            4'h5: result = a | b;
            4'h6: result = a ^ b;
            4'h7: result = ~a;
            4'h8: result = a;
            default: result = 8'h00;
        endcase
    end
endmodule
