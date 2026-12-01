`timescale 1ns/1ps

module tb_vga;
    reg clk = 1'b0;
    always #10 clk = ~clk;
    reg reset = 1'b1;
    reg write_valid = 1'b0;
    reg [3:0] write_address = 4'd0;
    reg [7:0] write_data = 8'd0;
    wire [3:0] red, green, blue;
    wire hsync, vsync;

    vga dut (
        .clk(clk), .reset(reset), .write_valid(write_valid),
        .write_address(write_address), .write_data(write_data),
        .red(red), .green(green), .blue(blue), .hsync(hsync), .vsync(vsync)
    );
    `include "checks.vh"

    task write_port;
        input [3:0] address;
        input [7:0] data;
        begin
            @(negedge clk);
            write_address = address;
            write_data = data;
            write_valid = 1'b1;
            @(negedge clk);
            write_valid = 1'b0;
        end
    endtask

    task verify_frame;
        input visible;
        input integer player_top;
        integer px, py;
        reg lit;
        begin
            for (py = 0; py < 525; py = py + 1) begin
                for (px = 0; px < 800; px = px + 1) begin
                    repeat (2) @(negedge clk);
                    lit = visible && py < 480 &&
                          ((px >= 120 && px < 140 && py >= player_top && py < player_top + 20) ||
                           (px >= 352 && px < 400 && (py < 160 || py >= 320)));
                    check({red, green, blue} == {12{lit}}, "incorrect rectangle, background, or blanking");
                    check(hsync == !(px >= 656 && px < 752), "incorrect horizontal sync timing");
                    check(vsync == !(py >= 490 && py < 492), "incorrect vertical sync timing");
                end
            end
        end
    endtask

    initial begin
        @(negedge clk);
        check({red, green, blue} == 0 && hsync && vsync, "VGA reset levels are incorrect");
        reset = 1'b0;
        fork
            begin
                verify_frame(1'b0, 0);
                verify_frame(1'b1, 80);
                verify_frame(1'b1, 120);
            end
            begin
                write_port(4'd0, 8'd20);
                write_port(4'd1, 8'd100);
                write_port(4'd2, 8'd40);
                write_port(4'd3, 8'd0);
                write_port(4'd0, 8'd30);
                repeat (800 * 525 * 2) @(negedge clk);
                write_port(4'd3, 8'd0);
            end
        join
        reset = 1'b1;
        @(negedge clk);
        check(!dut.scene_visible && !dut.commit_pending && {red, green, blue} == 0,
              "reset did not clear the VGA scene");
        $display("PASS tb_vga");
        $finish;
    end
endmodule
