module vga #(
    parameter integer CLK_HZ = 50_000_000
) (
    input        clk,
    input        reset,
    input        write_valid,
    input  [3:0] write_address,
    input  [7:0] write_data,
    output [3:0] red,
    output [3:0] green,
    output [3:0] blue,
    output reg   hsync,
    output reg   vsync
);
    localparam integer PIXEL_DIV = CLK_HZ <= 25_000_000 ? 1 : CLK_HZ / 25_000_000;
    localparam [8:0] PLAYER_X = 9'd30, PLAYER_SIZE = 9'd5,
                     OBSTACLE_WIDTH = 9'd12, GAP_HEIGHT = 9'd40;

    integer pixel_count;
    reg [9:0] x;
    reg [9:0] y;
    reg white;
    wire pixel_enable = pixel_count == PIXEL_DIV - 1;
    wire vertical_blank_start = pixel_enable && x == 0 && y == 480;

    reg [23:0] draft;
    reg [23:0] pending;
    reg [23:0] active;
    reg commit_pending;
    reg scene_visible;

    // World coordinates are in 4x4 pixel cells. Obstacle X is biased by its
    // width so it can travel off the left edge using an unsigned byte.
    wire [8:0] cell_x = {1'b0, x[9:2]};
    wire [8:0] cell_y = {1'b0, y[9:2]};
    wire [8:0] player_y = {1'b0, active[7:0]};
    wire [8:0] obstacle_x = {1'b0, active[15:8]};
    wire [8:0] gap_y = {1'b0, active[23:16]};
    wire [8:0] biased_x = cell_x + OBSTACLE_WIDTH;
    wire player = cell_x >= PLAYER_X && cell_x < PLAYER_X + PLAYER_SIZE &&
                  cell_y >= player_y && cell_y < player_y + PLAYER_SIZE;
    wire barrier = biased_x >= obstacle_x && biased_x < obstacle_x + OBSTACLE_WIDTH &&
                   (cell_y < gap_y || cell_y >= gap_y + GAP_HEIGHT);

    assign red = {4{white}};
    assign green = {4{white}};
    assign blue = {4{white}};

    always @(posedge clk) begin
        if (reset) begin
            pixel_count <= 0;
            x <= 0;
            y <= 0;
            hsync <= 1'b1;
            vsync <= 1'b1;
            white <= 1'b0;
        end else if (pixel_enable) begin
            pixel_count <= 0;
            hsync <= !(x >= 656 && x < 752);
            vsync <= !(y >= 490 && y < 492);
            white <= x < 640 && y < 480 && scene_visible && (player || barrier);
            if (x == 799) begin
                x <= 0;
                y <= y == 524 ? 10'd0 : y + 1'b1;
            end else begin
                x <= x + 1'b1;
            end
        end else begin
            pixel_count <= pixel_count + 1;
        end
    end

    always @(posedge clk) begin
        if (reset) begin
            draft <= 0;
            pending <= 0;
            active <= 0;
            commit_pending <= 1'b0;
            scene_visible <= 1'b0;
        end else begin
            if (vertical_blank_start && commit_pending) begin
                active <= pending;
                scene_visible <= 1'b1;
                commit_pending <= 1'b0;
            end
            if (write_valid) begin
                case (write_address)
                    4'd0: draft[7:0] <= write_data;
                    4'd1: draft[15:8] <= write_data;
                    4'd2: draft[23:16] <= write_data;
                    4'd3: begin
                        pending <= draft;
                        commit_pending <= 1'b1;
                    end
                    default: begin end
                endcase
            end
        end
    end
endmodule
