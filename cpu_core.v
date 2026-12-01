module cpu_core (
    input             clk,
    input             reset,
    input      [15:0] instruction,
    input             instruction_valid,
    output            out_valid,
    output      [7:0] out_data,
    output            port_read_valid,
    output      [3:0] port_read_address,
    input       [7:0] port_read_data,
    output            video_write_valid,
    output      [3:0] video_write_address,
    output      [7:0] video_write_data
);
    wire [3:0] opcode = instruction[15:12];
    wire [7:0] a;
    wire [7:0] b;
    wire [7:0] alu_result;
    wire       register_write;
    wire       use_immediate;
    wire       output_request;
    wire       port_read;
    wire       video_write;
    wire       execute = instruction_valid && !reset;
    wire [7:0] write_data = port_read ? port_read_data :
                            use_immediate ? instruction[7:0] : alu_result;

    control_unit decoder (
        .opcode(opcode),
        .register_write(register_write),
        .use_immediate(use_immediate),
        .output_request(output_request),
        .port_read(port_read),
        .video_write(video_write)
    );

    register_file regs (
        .clk(clk),
        .reset(reset),
        .write_enable(execute && register_write),
        .write_address(instruction[11:8]),
        .write_data(write_data),
        .read_address_a(instruction[7:4]),
        .read_address_b(instruction[3:0]),
        .read_data_a(a),
        .read_data_b(b)
    );

    alu datapath (
        .opcode(opcode),
        .a(a),
        .b(b),
        .result(alu_result)
    );

    // The receiver of this interface captures out_data on the execution edge.
    assign out_valid = execute && output_request;
    assign out_data = a;
    assign port_read_valid = execute && port_read;
    assign port_read_address = instruction[3:0];
    assign video_write_valid = execute && video_write;
    assign video_write_address = instruction[11:8];
    assign video_write_data = a;
endmodule
