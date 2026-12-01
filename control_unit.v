module control_unit (
    input      [3:0] opcode,
    output reg       register_write,
    output reg       use_immediate,
    output reg       output_request,
    output reg       port_read,
    output reg       video_write
);
    always @* begin
        register_write = 1'b0;
        use_immediate = 1'b0;
        output_request = 1'b0;
        port_read = 1'b0;
        video_write = 1'b0;

        case (opcode)
            4'h1: begin
                register_write = 1'b1;
                use_immediate = 1'b1;
            end
            4'h2, 4'h3, 4'h4, 4'h5, 4'h6, 4'h7, 4'h8:
                register_write = 1'b1;
            4'h9: output_request = 1'b1;
            4'hA: begin
                register_write = 1'b1;
                port_read = 1'b1;
            end
            4'hB: video_write = 1'b1;
            default: begin end
        endcase
    end
endmodule
