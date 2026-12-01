`timescale 1ns/1ps

module tb_top #(
    parameter CLK_HZ = 50_000_000,
    parameter BAUD_RATE = 9600
);
    localparam CLK_HALF_NS = 500_000_000 / CLK_HZ;
    localparam BIT_NS = (1_000_000_000 + BAUD_RATE / 2) / BAUD_RATE;
    reg clk = 1'b0;
    always #CLK_HALF_NS clk = ~clk;
    reg reset_n = 1'b0;
    reg flap_n = 1'b1;
    reg rx = 1'b1;
    wire tx;
    wire [7:0] leds;
    reg [7:0] received [0:15];
    reg [7:0] sampled_byte;
    integer received_count = 0;
    integer instruction_count = 0;
    integer bit_number;
    reg previous_valid = 1'b0;

    top #(.CLK_HZ(CLK_HZ), .BAUD_RATE(BAUD_RATE)) dut (
        .clk(clk), .reset_n(reset_n), .flap_n(flap_n),
        .uart_rx(rx), .uart_tx(tx), .leds(leds)
    );
    `include "checks.vh"

    always @(posedge clk) begin
        if (!dut.reset && dut.instruction_valid) begin
            check(!previous_valid, "instruction-valid lasted more than one clock");
            instruction_count = instruction_count + 1;
        end
        previous_valid = dut.instruction_valid;
    end

    // Decode the wire at the nominal baud independently of the DUT counter.
    always begin
        @(negedge tx);
        #(BIT_NS / 2);
        check(tx == 1'b0, "missing UART start bit");
        for (bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
            #BIT_NS;
            sampled_byte[bit_number] = tx;
        end
        #BIT_NS;
        check(tx == 1'b1, "missing UART stop bit");
        received[received_count] = sampled_byte;
        received_count = received_count + 1;
    end

    task send_byte;
        input [7:0] data;
        integer i;
        begin
            rx = 1'b0;
            #BIT_NS;
            for (i = 0; i < 8; i = i + 1) begin
                rx = data[i];
                #BIT_NS;
            end
            rx = 1'b1;
            #BIT_NS;
        end
    endtask

    task send_word;
        input [15:0] word;
        begin
            send_byte(word[15:8]);
            send_byte(word[7:0]);
        end
    endtask

    initial begin
        #103;
        reset_n = 1'b1;
        #BIT_NS;
        check(tx == 1'b1 && leds == 8'h00, "UART or LEDs did not reset");
        send_word(16'h1105);
        send_word(16'h1203);
        send_word(16'h2312);
        check(leds == 8'h00, "arithmetic changed the LEDs before OUT");
        send_word(16'h9030);
        #(BIT_NS * 12);
        check(instruction_count == 4 && received_count == 1 && received[0] == 8'h08,
              "demo did not execute once per word and return exactly 0x08");
        check(leds == 8'h08, "demo did not light LEDR3 alone");
        $display("Demo UART reply: %0d (0x%02x)", received[0], received[0]);

        send_word(16'h9010);
        send_word(16'h9020);
        #(BIT_NS * 12);
        check(instruction_count == 6 && received_count == 3,
              "consecutive OUT instructions were lost or duplicated");
        check(received[1] == 8'h05 && received[2] == 8'h03,
              "consecutive OUT replies were reordered or corrupt");

        // Block TX acceptance, then release it as another OUT executes.
        force dut.tx_accept = 1'b0;
        send_word(16'h9030);
        #(BIT_NS * 12);
        check(dut.tx_pending && leds == 8'h08 && received_count == 3 && tx,
              "pending reply was not retained while TX was unavailable");
        fork
            send_word(16'h9010);
            begin
                @(posedge dut.out_valid);
                @(negedge clk);
                release dut.tx_accept;
            end
        join
        #(BIT_NS * 22);
        check(instruction_count == 8 && received_count == 5,
              "TX release lost or duplicated a pending reply");
        check(received[3] == 8'h08 && received[4] == 8'h05,
              "pending reply was overwritten or sent out of order");

        force dut.tx_accept = 1'b0;
        send_word(16'h9020);
        send_byte(8'h1F);
        flap_n = 1'b0;
        #BIT_NS;
        flap_n = 1'b1;
        check(dut.flap_pending, "KEY1 press was not latched before reset");
        check(instruction_count == 9 && dut.tx_pending, "partial word or pending reply setup failed");
        reset_n = 1'b0;
        #BIT_NS;
        check(!dut.tx_pending && leds == 8'h00, "reset did not clear the reply and LEDs");
        check(!dut.flap_pending, "reset did not clear the latched KEY1 press");
        release dut.tx_accept;
        reset_n = 1'b1;
        #BIT_NS;
        send_word(16'h9030);
        #(BIT_NS * 12);
        check(instruction_count == 10 && received_count == 6 && received[5] == 8'h00,
              "board reset failed to clear the register file or partial instruction");

        send_word(16'h1FA5);
        send_word(16'h90F0);
        send_word(16'h1F00);
        #(BIT_NS * 12);
        check(leds == 8'hA5 && received_count == 7 && received[6] == 8'hA5,
              "LEDs did not retain the displayed register byte");
        flap_n = 1'b0;
        #BIT_NS;
        flap_n = 1'b1;
        send_word(16'hA101);
        send_word(16'h9010);
        send_word(16'hA100);
        send_word(16'h9010);
        flap_n = 1'b0;
        #BIT_NS;
        send_word(16'hA100);
        send_word(16'h9010);
        send_word(16'hA100);
        send_word(16'h9010);
        flap_n = 1'b1;
        #(BIT_NS * 12);
        check(received_count == 11 && received[7] == 8'h00 && received[8] == 8'hFF &&
              received[9] == 8'hFF && received[10] == 8'h00,
              "IN did not retain a tap, consume it once, or ignore a held key");

        send_word(16'h1138);
        send_word(16'h12AC);
        send_word(16'h131E);
        send_word(16'hB010);
        send_word(16'hB120);
        send_word(16'hB230);
        send_word(16'hB300);
        #17_000_000;
        check(dut.display.scene_visible && dut.display.active == 24'h1EAC38,
              "UART VOUT did not commit the scene");
        check(received_count == 11 && leds == 8'h00, "VOUT changed the UART or LEDs");
        $display("PASS tb_top");
        $finish;
    end
endmodule
