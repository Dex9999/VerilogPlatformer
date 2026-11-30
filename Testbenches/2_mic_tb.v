`timescale 1ns/1ps

module tb_yell_detect;

    parameter SAMPLE_CLKS = 1000;               // clocks per audio sample (~50 kHz)
    parameter [23:0] HOLD_CLKS = 24'd7500000;   // real value; lower it for a faster sim

    reg clock = 0, resetn = 0, sample_valid = 0;
    reg signed [15:0] sample = 0;
    wire yell;
    wire [9:0] level;
    integer errors = 0;

    yell_detect #(.HOLD_CLKS(HOLD_CLKS)) dut (
        .clock(clock), .resetn(resetn),
        .sample_valid(sample_valid), .sample(sample),
        .yell(yell), .level(level));

    always #10 clock = ~clock;                  // 50 MHz

    // internal signals mirrored so they show up in the testbench scope
    wire        [15:0] env      = dut.env;
    wire        [23:0] hold     = dut.hold;
    wire signed [23:0] dc       = dut.dc;
    wire signed [15:0] centred  = dut.centred;
    wire        [15:0] mag      = dut.mag;

    // send one sample, then idle until the next sample slot
    task send(input signed [15:0] s);
    begin
        @(negedge clock);
        sample = s; sample_valid = 1'b1;
        @(negedge clock);
        sample_valid = 1'b0;
        repeat (SAMPLE_CLKS-2) @(negedge clock);
    end
    endtask

    // automatic logging of yell transitions
    always @(posedge yell) if (resetn)
        $display("[%0t ns] yell ROSE: env=%0d hold=%0d", $time, env, hold);

    always @(negedge yell) if (resetn) begin
        $display("[%0t ns] yell FELL: env=%0d hold=%0d", $time, env, hold);
        if (hold != 0 || env >= 16'd1500) begin
            errors = errors + 1;
            $display("  ERROR: yell fell while hold!=0 or env>=THRESH_OFF");
        end
    end

    integer i, n;
    initial begin
        repeat (5) @(negedge clock);
        resetn = 1;

        // 1. silence: yell must stay low
        for (i = 0; i < 50; i = i + 1) send(16'sd0);
        if (yell) begin errors = errors + 1; $display("ERROR: yell high in silence"); end

        // 2. loud square wave: yell must turn on
        for (i = 0; i < 200; i = i + 1) send((i % 2) ? -16'sd10000 : 16'sd10000);
        if (!yell) begin errors = errors + 1; $display("ERROR: yell not high after loud input"); end

        // 3. silence again: wait for yell to drop (with a timeout)
        n = 0;
        while (yell && n < 30000) begin send(16'sd0); n = n + 1; end
        if (yell) begin errors = errors + 1; $display("ERROR: yell never fell"); end

        $display("DONE: errors = %0d", errors);
        $stop;
    end

endmodule