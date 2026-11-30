`timescale 1ns/1ps

module tb_wall;

    parameter KK = 4;                              // fast sim; the real design uses WALL_KK

    localparam XSCREEN = 160, YSCREEN = 120, NPL = 5;
    localparam [2:0] SKY = 3'b001, GROUND = 3'b110, MPLAT = 3'b010, WALL_C = 3'b100;
    localparam GROUND_Y   = 112;
    localparam DRAWS_FULL = 117 * 120 * 4;         // rows 0..116, 480 pixels per pass

    reg clock = 0, resetn = 0;
    reg start = 0, kill = 0, gnt_en = 1;
    reg [7:0] x_in = 0;
    reg [6:0] y_in = 0;
    reg [7:0] avoid_x = 8'd200;                    // player parked far away by default
    reg [6:0] avoid_y = 7'd127;
    reg [NPL*8-1:0] mp_ox;
    reg [NPL*7-1:0] mp_oy;
    reg [6:0] ground_y = GROUND_Y;

    wire req, busy, done, dying, VGA_write;
    wire [7:0] VGA_x, obj_x;
    wire [6:0] VGA_y, obj_y;
    wire [2:0] VGA_color;
    wire gnt = req & gnt_en;                       // ideal arbiter, can be blocked

    wall #(.KK(KK), .sky_color(SKY), .GROUND_COLOR(GROUND), .NPL(NPL)) dut (
        .resetn(resetn), .clock(clock), .gnt(gnt), .req(req),
        .VGA_x(VGA_x), .VGA_y(VGA_y), .VGA_color(VGA_color), .VGA_write(VGA_write),
        .start(start), .done(done), .busy(busy),
        .x_in(x_in), .y_in(y_in), .obj_x(obj_x), .obj_y(obj_y),
        .avoid_x(avoid_x), .avoid_y(avoid_y), .kill(kill), .dying(dying),
        .mp_ox(mp_ox), .mp_oy(mp_oy), .ground_y(ground_y));

    always #10 clock = ~clock;                     // 50 MHz

    integer errors = 0;

    task check(input cond, input [8*40-1:0] msg);
    begin
        if (!cond) begin
            errors = errors + 1;
            $display("ERROR @%0t: %0s", $time, msg);
        end
    end
    endtask

    // ---------------- framebuffer model ----------------
    reg [2:0] fb     [0:XSCREEN*YSCREEN-1];
    reg [2:0] golden [0:XSCREEN*YSCREEN-1];

    // what should be under (x,y): ground, else moving platform, else sky
    function [2:0] bg_at(input integer x, input integer y);
        integer n, dx, dy;
        reg on_p;
        begin
            on_p = 1'b0;
            for (n = 0; n < NPL; n = n + 1) begin
                dx = x - mp_ox[n*8 +: 8];
                dy = y - mp_oy[n*7 +: 7];
                if (dy >= 0 && dy <= 3 && dx >= 0 && dx <= 19)
                    case (dy)
                        0: on_p = 1'b1;
                        1: if (dx >= 2 && dx <= 17) on_p = 1'b1;
                        2: if (dx >= 5 && dx <= 14) on_p = 1'b1;
                        3: if (dx >= 7 && dx <= 12) on_p = 1'b1;
                    endcase
            end
            bg_at = (y >= ground_y) ? GROUND : (on_p ? MPLAT : SKY);
        end
    endfunction

    task init_fb;
        integer xx, yy;
        begin
            for (yy = 0; yy < YSCREEN; yy = yy + 1)
                for (xx = 0; xx < XSCREEN; xx = xx + 1) begin
                    golden[yy*XSCREEN + xx] = bg_at(xx, yy);
                    fb[yy*XSCREEN + xx]     = golden[yy*XSCREEN + xx];
                end
        end
    endtask

    task compare_fb(input [8*40-1:0] msg);
        integer n, bad;
        begin
            bad = 0;
            for (n = 0; n < XSCREEN*YSCREEN; n = n + 1)
                if (fb[n] !== golden[n]) begin
                    bad = bad + 1;
                    if (bad <= 3)
                        $display("  mismatch x=%0d y=%0d fb=%b want=%b", n % XSCREEN, n / XSCREEN, fb[n], golden[n]);
                end
            if (bad != 0) begin
                errors = errors + 1;
                $display("ERROR: %0s: %0d pixels wrong", msg, bad);
            end
        end
    endtask

    // ---------------- monitors ----------------
    integer draw_cnt, erase_cnt, done_cnt, done_y, box_writes;
    reg saw_dying;
    reg [6:0] last_y;

    wire in_box = (VGA_x + 5 >= avoid_x) && (VGA_x <= avoid_x + 5) &&
                  (VGA_y + 6 >= avoid_y) && (VGA_y <= avoid_y + 6);

    task clear_counters;
    begin
        draw_cnt = 0; erase_cnt = 0; done_cnt = 0; done_y = 0; box_writes = 0; saw_dying = 1'b0;
    end
    endtask

    always @(posedge clock) begin
        if (VGA_write) begin
            if (!busy) begin errors = errors + 1; $display("ERROR @%0t: write while idle", $time); end
            if (!req)  begin errors = errors + 1; $display("ERROR @%0t: write without req", $time); end
            if (in_box) box_writes = box_writes + 1;
            if (VGA_x < XSCREEN && VGA_y < YSCREEN)
                fb[VGA_y*XSCREEN + VGA_x] = VGA_color;
            else begin
                errors = errors + 1;
                $display("ERROR @%0t: write off screen x=%0d y=%0d", $time, VGA_x, VGA_y);
            end
            if (VGA_color == WALL_C) draw_cnt  = draw_cnt + 1;
            else                     erase_cnt = erase_cnt + 1;
        end
        if (done)  begin done_cnt = done_cnt + 1; done_y = obj_y; end
        if (dying) saw_dying = 1'b1;
        if (busy) begin
            if (obj_y < last_y || obj_y > last_y + 1) begin
                errors = errors + 1; $display("ERROR @%0t: y jumped %0d -> %0d", $time, last_y, obj_y);
            end
            if (obj_x !== x_in) begin
                errors = errors + 1; $display("ERROR @%0t: x moved to %0d", $time, obj_x);
            end
            last_y = obj_y;
        end
        else
            last_y = y_in;
    end

    // ---------------- helpers ----------------
    task launch(input [7:0] xx);                   // one-clock start pulse
    begin
        x_in = xx; y_in = 7'd0;
        @(negedge clock); start = 1'b1;
        @(negedge clock); start = 1'b0;
    end
    endtask

    task wait_idle(input integer max_clks);
        integer n;
        begin
            n = 0;
            while (busy && n < max_clks) begin @(posedge clock); n = n + 1; end
            if (busy) begin errors = errors + 1; $display("ERROR: wall still busy after %0d clocks", max_clks); end
            repeat (2) @(negedge clock);           // lets dying clear
        end
    endtask

    task full_fall(input [7:0] xx);
    begin
        init_fb; clear_counters;
        launch(xx);
        check(busy === 1'b1,                  "busy after start");
        check(dying === 1'b0,                 "dying low at start");
        check(obj_x === xx && obj_y === 7'd0, "starts at x_in, row 0");
        wait_idle(300000);
        check(done_cnt == 1,                  "exactly one done pulse");
        check(done_y == 116,                  "stops at row 116");
        check(saw_dying == 1'b0,              "dying never raised");
        check(draw_cnt  == DRAWS_FULL,        "draw pixel count");
        check(erase_cnt == DRAWS_FULL,        "erase pixel count");
        check(req === 1'b0,                   "bus released");
        compare_fb("full fall leaves background");
    end
    endtask

    task kill_run(input integer phase);
        integer kill_y;
        begin
            init_fb; clear_counters;
            launch(8'd0);
            wait (obj_y >= 30);
            @(negedge clock);
            repeat (phase) @(negedge clock);
            kill_y = obj_y;
            kill = 1'b1; @(negedge clock); kill = 1'b0;     // 1-clock kill pulse
            #1 check(dying === 1'b1, "dying set by 1-clock kill");
            wait_idle(5000);
            check(done_cnt == 1,                          "kill: one done pulse");
            check(done_y >= kill_y && done_y <= kill_y + 1, "kill: stopped within 1 row");
            check(dying === 1'b0,                         "kill: dying cleared");
            check(req === 1'b0,                           "kill: bus released");
            compare_fb("kill leaves background");
        end
    endtask

    // ---------------- test sequence ----------------
    integer ph;
    initial begin
        mp_ox = 0;
        mp_oy = {NPL{7'd125}};                          // off screen
        mp_ox[0*8 +: 8] = 8'd50;  mp_oy[0*7 +: 7] = 7'd30;
        mp_ox[1*8 +: 8] = 8'd100; mp_oy[1*7 +: 7] = 7'd60;
        mp_ox[2*8 +: 8] = 8'd10;  mp_oy[2*7 +: 7] = 7'd90;
        clear_counters;

        resetn = 0;
        repeat (5) @(negedge clock);
        resetn = 1;
        repeat (2) @(negedge clock);
        check(busy === 1'b0 && req === 1'b0, "idle after reset");

        // 1. full fall, both gap sides
        full_fall(8'd0);
        full_fall(8'd40);

        // 2. kill at different phases of the draw/erase/wait cycle
        for (ph = 0; ph < 8; ph = ph + 1)
            kill_run(ph * 131);

        // 3. kill while idle must not affect the next wall
        @(negedge clock); kill = 1'b1; repeat (3) @(negedge clock); kill = 1'b0;
        check(dying === 1'b0, "kill ignored while idle");
        full_fall(8'd0);

        // 4. player box in the wall's path
        avoid_x = 8'd60; avoid_y = 7'd58;
        init_fb; clear_counters;
        launch(8'd0);
        wait_idle(300000);
        check(done_cnt == 1,                          "player test: finished");
        check(box_writes == 0,                        "no writes inside player box");
        check(draw_cnt > 0 && draw_cnt < DRAWS_FULL,  "some pixels skipped for player");
        compare_fb("player box untouched, rest restored");
        avoid_x = 8'd200; avoid_y = 7'd127;

        // 5. reset mid-fall, then it still works
        clear_counters;
        launch(8'd0);
        wait (obj_y >= 20);
        @(negedge clock); resetn = 1'b0;
        repeat (2) @(negedge clock);
        check(busy === 1'b0,  "reset: idle");
        check(dying === 1'b0, "reset: dying low");
        check(req === 1'b0,   "reset: req low");
        resetn = 1'b1;
        repeat (2) @(negedge clock);
        kill_run(0);

        // 6. no grant: wall must wait, then proceed when granted
        init_fb; clear_counters; gnt_en = 1'b0;
        launch(8'd40);
        repeat (500) @(negedge clock);
        check(req === 1'b1,                "waiting: req held");
        check(draw_cnt + erase_cnt == 0,   "no writes without grant");
        check(obj_y === 7'd0,              "no movement without grant");
        gnt_en = 1'b1;
        repeat (100) @(negedge clock);
        check(draw_cnt > 0,                "draws once granted");
        @(negedge clock); kill = 1'b1; @(negedge clock); kill = 1'b0;
        wait_idle(5000);
        check(done_cnt == 1,               "grant test: finished");
        compare_fb("grant test leaves background");

        if (errors == 0) $display("PASS: tb_wall");
        else             $display("FAIL: tb_wall, %0d errors", errors);
        $stop;
    end

    initial begin                                   // watchdog
        #200_000_000;
        $display("TIMEOUT");
        $stop;
    end

endmodule