`timescale 1ns/1ps

module tb_score;

    parameter TICK = 4;                 // clocks per point in simulation

    reg clock = 0, resetn = 0, in_idle = 1, in_play = 0;
    wire [3:0] sd0, sd1, sd2, sd3;
    integer errors = 0;

    score_counter #(.TICK_CLKS(TICK)) dut (
        .clock(clock), .resetn(resetn), .in_idle(in_idle), .in_play(in_play),
        .sd0(sd0), .sd1(sd1), .sd2(sd2), .sd3(sd3));

    always #10 clock = ~clock;          // 50 MHz

    wire [13:0] value = sd3*1000 + sd2*100 + sd1*10 + sd0;

    task expect_val(input integer want, input [8*40-1:0] msg);
    begin
        if (value !== want) begin
            errors = errors + 1;
            if (errors < 15)
                $display("ERROR @%0t: %0s: expected %0d, got %0d%0d%0d%0d",
                         $time, msg, want, sd3, sd2, sd1, sd0);
        end
    end
    endtask

    // every digit must always be a valid BCD digit
    always @(posedge clock)
        if (sd0 > 9 || sd1 > 9 || sd2 > 9 || sd3 > 9) begin
            errors = errors + 1;
            $display("ERROR @%0t: non-BCD digit %0d %0d %0d %0d", $time, sd3, sd2, sd1, sd0);
        end

    // 7-segment decoder
    reg  [3:0] hd;
    wire [6:0] hseg;
    reg  [6:0] segs [0:9];
    hex7seg HX (hd, hseg);

    integer t, i, j;
    initial begin
        // 1. reset
        resetn = 0; in_idle = 1; in_play = 0;
        repeat (5) @(posedge clock);
        #1 expect_val(0, "after reset");
        resetn = 1;

        // 2. idle: no counting
        repeat (100) @(posedge clock);
        #1 expect_val(0, "idle holds 0");

        // 3. first point takes exactly TICK clocks
        in_idle = 0; in_play = 1;
        repeat (TICK-1) @(posedge clock);
        #1 expect_val(0, "one clock before first point");
        @(posedge clock);
        #1 expect_val(1, "first point");

        // 4. count through every rollover (9->10, 99->100, 999->1000)
        for (t = 2; t <= 1005; t = t + 1) begin
            repeat (TICK) @(posedge clock);
            #1 expect_val(t, "counting");
        end

        // 5. game over: in_play drops mid-tick, value must hold
        repeat (2) @(posedge clock);
        #1 in_play = 0;
        repeat (1000) @(posedge clock);
        #1 expect_val(1005, "holds in game over");

        // 6. reset clears the score AND the partial tick
        resetn = 0;
        @(posedge clock);
        #1 expect_val(0, "reset clears score");
        resetn = 1; in_idle = 1;
        repeat (3) @(posedge clock);
        #1 expect_val(0, "idle after reset");
        in_idle = 0; in_play = 1;
        repeat (TICK-1) @(posedge clock);
        #1 expect_val(0, "tick counter cleared by reset");
        @(posedge clock);
        #1 expect_val(1, "first point after reset");

        // 7. in_idle clears an active score
        repeat (3*TICK) @(posedge clock);
        #1 expect_val(4, "counting before idle");
        in_play = 0; in_idle = 1;
        @(posedge clock);
        #1 expect_val(0, "idle clears score");

        // 8. saturation at 9999
        in_idle = 0; in_play = 1;
        for (t = 1; t <= 10010; t = t + 1) begin
            repeat (TICK) @(posedge clock);
            #1 expect_val((t > 9999) ? 9999 : t, "saturation");
        end

        // 9. 7-segment decoder spot checks
        for (i = 0; i < 10; i = i + 1) begin
            hd = i; #1 segs[i] = hseg;
        end
        if (segs[0] !== 7'b1000000) begin errors = errors + 1; $display("ERROR: hex 0"); end
        if (segs[1] !== 7'b1111001) begin errors = errors + 1; $display("ERROR: hex 1"); end
        if (segs[8] !== 7'b0000000) begin errors = errors + 1; $display("ERROR: hex 8"); end
        for (i = 0; i < 10; i = i + 1)
            for (j = i + 1; j < 10; j = j + 1)
                if (segs[i] === segs[j]) begin
                    errors = errors + 1; $display("ERROR: hex %0d and %0d look the same", i, j);
                end
        for (i = 10; i < 16; i = i + 1) begin
            hd = i; #1;
            if (hseg !== 7'b1111111) begin errors = errors + 1; $display("ERROR: hex %0d not blank", i); end
        end

        if (errors == 0) $display("PASS: tb_score");
        else             $display("FAIL: tb_score, %0d errors", errors);
        $stop;
    end

endmodule