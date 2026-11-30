`timescale 1ns/1ps
// ============================================================================
// Simple demo testbench for player_object
// Prints every FSM state change and every button press, so you can see how
// the buttons drive the FSM.
//
//   vlog player_object.v helpers.v tb_player_simple.v
//   vsim work.tb_player_simple
//   do wave.do
//   run -all
// ============================================================================
module tb_player_simple;

    reg clk = 1'b0;
    reg resetn;
    reg key_right, key_left, yell;

    wire [7:0] vga_x;
    wire [6:0] vga_y;
    wire [2:0] vga_color;
    wire       vga_write;

    // KK = 5 -> fast "speed" counter so the demo is short
    player_object #(.KK(5)) dut (
        .Resetn(resetn),
        .Clock(clk),
        .key_right(key_right),
        .key_left(key_left),
        .yell_pressed(yell),
        .VGA_x(vga_x),
        .VGA_y(vga_y),
        .VGA_color(vga_color),
        .VGA_write(vga_write)
    );

    always #10 clk = ~clk;   // 50 MHz

    // ------------------------------------------------------------------
    // State names
    // ------------------------------------------------------------------
    function [8*12-1:0] sname;
        input [2:0] s;
        case (s)
            3'b000: sname = "A_INIT";
            3'b001: sname = "B_WAIT";
            3'b010: sname = "C_ERASE";
            3'b011: sname = "D_ERASE_ROW";
            3'b100: sname = "E_MOVE";
            3'b101: sname = "F_DRAW";
            3'b110: sname = "G_DRAW_ROW";
            3'b111: sname = "H_DONE";
            default: sname = "???";
        endcase
    endfunction

    // ------------------------------------------------------------------
    // Print FSM state changes
    // (the per-row loops D->C and G->F are skipped so the log stays short)
    // ------------------------------------------------------------------
    reg [2:0] prev;
    initial prev = 3'bxxx;

    always @(posedge clk) begin
        if (dut.y_Q !== prev) begin
            if (!((prev == 3'b011 && dut.y_Q == 3'b010) ||
                  (prev == 3'b110 && dut.y_Q == 3'b101)))
                $display("%8t ns | %-11s -> %-11s | X=%0d Y=%0d  yell_drawn=%b",
                         $time/1000, sname(prev), sname(dut.y_Q),
                         dut.X, dut.Y, dut.yell_drawn);
            prev = dut.y_Q;
        end
    end

    // ------------------------------------------------------------------
    // Print button changes
    // ------------------------------------------------------------------
    always @(key_right) if (resetn) $display("%8t ns | >>> BUTTON  right (KEY1) %s", $time/1000, key_right ? "PRESSED" : "released");
    always @(key_left)  if (resetn) $display("%8t ns | >>> BUTTON  left  (KEY3) %s", $time/1000, key_left  ? "PRESSED" : "released");
    always @(yell)      if (resetn) $display("%8t ns | >>> BUTTON  yell  (KEY2) %s", $time/1000, yell      ? "PRESSED" : "released");

    // redraw finished = first cycle of B after H
    reg [2:0] pq;
    always @(posedge clk) pq <= dut.y_Q;
    wire draw_done = (dut.y_Q === 3'b001) && (pq === 3'b111);

    // ------------------------------------------------------------------
    // Stimulus
    // ------------------------------------------------------------------
    initial begin
        resetn = 1'b0; key_right = 1'b0; key_left = 1'b0; yell = 1'b0;
        repeat (5) @(posedge clk);
        #1 resetn = 1'b1;
        $display("---- reset released: FSM draws the sprite once ----");

        @(posedge draw_done);
        repeat (50) @(posedge clk);

        $display("---- hold RIGHT for 3 redraws: X should go 80 -> 83 ----");
        #1 key_right = 1'b1;
        repeat (3) @(posedge draw_done);
        #1 key_right = 1'b0;
        repeat (100) @(posedge clk);

        $display("---- hold LEFT for 2 redraws: X should go 83 -> 81 ----");
        #1 key_left = 1'b1;
        repeat (2) @(posedge draw_done);
        #1 key_left = 1'b0;
        repeat (100) @(posedge clk);

        $display("---- press YELL: FSM redraws in place, X does not change ----");
        #1 yell = 1'b1;
        @(posedge draw_done);
        repeat (100) @(posedge clk);

        $display("---- release YELL: FSM redraws again ----");
        #1 yell = 1'b0;
        @(posedge draw_done);
        repeat (100) @(posedge clk);

        $display("---- no buttons: FSM should sit in B_WAIT ----");
        repeat (1000) @(posedge clk);

        $display("---- done ----");
        $stop;
    end

endmodule