`timescale 1ns/1ps

module tb_cpu_core;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg reset = 1'b1;
    reg [15:0] instruction = 16'h0000;
    reg instruction_valid = 1'b0;
    wire out_valid;
    wire [7:0] out_data;
    integer outputs_seen = 0;

    cpu_core dut (
        .clk(clk), .reset(reset), .instruction(instruction),
        .instruction_valid(instruction_valid), .out_valid(out_valid), .out_data(out_data),
        .port_read_data(8'h00)
    );
    `include "checks.vh"

    always @(posedge clk)
        if (out_valid)
            outputs_seen <= outputs_seen + 1;

    task issue;
        input [15:0] word;
        input expected_valid;
        input [7:0] expected_data;
        begin
            instruction = word;
            instruction_valid = 1'b1;
            #1;
            check(out_valid == expected_valid, "unexpected OUT request");
            if (expected_valid)
                check(out_data == expected_data, "incorrect register value on OUT");
            @(negedge clk);
        end
    endtask

    initial begin
        @(negedge clk);
        reset = 1'b0;
        issue(16'h9000, 1, 8'h00);
        issue(16'h11F0, 0, 0);
        issue(16'h1235, 0, 0);
        issue(16'h2312, 0, 0);
        issue(16'h9030, 1, 8'h25);
        issue(16'h3302, 0, 0);
        issue(16'h9030, 1, 8'hCB);
        issue(16'h4312, 0, 0);
        issue(16'h9030, 1, 8'h30);
        issue(16'h5312, 0, 0);
        issue(16'h9030, 1, 8'hF5);
        issue(16'h6312, 0, 0);
        issue(16'h9030, 1, 8'hC5);
        issue(16'h731F, 0, 0);
        issue(16'h9030, 1, 8'h0F);
        issue(16'h803F, 0, 0);
        issue(16'h0333, 0, 0);
        issue(16'hC333, 0, 0);
        issue(16'h9F3F, 1, 8'h0F);
        issue(16'h9000, 1, 8'h0F);

        // Leave an increment instruction on the bus with valid low after one use.
        issue(16'h1F01, 0, 0);
        issue(16'h20F0, 0, 0);
        instruction_valid = 1'b0;
        repeat (3) @(negedge clk);
        issue(16'h9000, 1, 8'h10);
        reset = 1'b1;
        issue(16'h9000, 0, 0);
        reset = 1'b0;
        issue(16'h9000, 1, 8'h00);
        instruction_valid = 1'b0;
        repeat (2) @(negedge clk);
        check(out_valid == 0 && outputs_seen == 11, "incorrect number of OUT executions");
        $display("PASS tb_cpu_core");
        $finish;
    end
endmodule
