`timescale 1ns/1ps
// ============================================================================
// Testbench: a fake PS/2 keyboard drives the PS2_Controller you were given
// (bit by bit on PS2_CLK / PS2_DAT), and ps2_keys decodes the result.
//
//   vlog Altera_UP_PS2_Command_Out.v Altera_UP_PS2_Data_In.v PS2_Controller.v ps2_keys.v tb_ps2_keys.v
//   vsim work.tb_ps2_keys
//   add wave /tb_ps2_keys/PS2_CLK /tb_ps2_keys/PS2_DAT
//   add wave -radix hex /tb_ps2_keys/received_data
//   add wave /tb_ps2_keys/received_data_en /tb_ps2_keys/left /tb_ps2_keys/right /tb_ps2_keys/jump /tb_ps2_keys/yell
//   run -all
// ============================================================================
module tb_ps2_keys;

    reg CLOCK_50 = 1'b0;
    reg reset = 1'b1;                     // active high
    always #10 CLOCK_50 = ~CLOCK_50;      // 50 MHz

    // ---- the PS/2 bus: two open-collector lines with pull-ups ----
    // Whoever wants a 0 pulls the line low; nobody driving = pulled up to 1.
    tri1 PS2_CLK;
    tri1 PS2_DAT;
    reg kb_clk_low = 1'b0;                // keyboard pulls the clock low
    reg kb_dat_low = 1'b0;                // keyboard pulls the data low
    assign PS2_CLK = kb_clk_low ? 1'b0 : 1'bz;
    assign PS2_DAT = kb_dat_low ? 1'b0 : 1'bz;

    // ---- the course controller (receive only: no commands are sent) ----
    wire [7:0] received_data;
    wire       received_data_en;

    PS2_Controller PS2 (
        .CLOCK_50(CLOCK_50),
        .reset(reset),
        .the_command(8'h00),
        .send_command(1'b0),
        .PS2_CLK(PS2_CLK),
        .PS2_DAT(PS2_DAT),
        .command_was_sent(),
        .error_communication_timed_out(),
        .received_data(received_data),
        .received_data_en(received_data_en));

    // ---- the decoder under test ----
    wire left, right, jump, yell;
    ps2_keys KEYS (CLOCK_50, reset, received_data, received_data_en, left, right, jump, yell);

    // ------------------------------------------------------------------
    // Keyboard model: sends one byte as an 11-bit PS/2 frame.
    //   start(0), d0..d7 (LSB first), odd parity, stop(1)
    // The keyboard changes data while the clock is HIGH, then pulls the clock
    // low and releases it; the data is still valid at the rising edge, which is
    // where the course controller samples it. Bit time = 80 us (12.5 kHz).
    // ------------------------------------------------------------------
    task send_byte;
        input [7:0] b;
        reg [10:0] frame;
        integer i;
        begin
            frame = {1'b1, ~^b, b, 1'b0};     // [10]=stop [9]=parity [8:1]=data [0]=start
            for (i = 0; i < 11; i = i + 1) begin
                kb_dat_low = ~frame[i];       // put the bit on the data line
                #20000;                       // 20 us before the falling edge
                kb_clk_low = 1'b1;            // clock falls
                #40000;                       // 40 us low
                kb_clk_low = 1'b0;            // clock rises (controller samples here)
                #20000;                       // 20 us hold
            end
            kb_dat_low = 1'b0;                // release data (idle = high)
            #100000;                          // gap before the next byte
        end
    endtask

    // ------------------------------------------------------------------
    // Checker
    // ------------------------------------------------------------------
    integer errors = 0;

    task check;
        input exp_left, exp_right, exp_jump, exp_yell;
        input [8*44-1:0] what;
        begin
            if ({left, right, jump, yell} !== {exp_left, exp_right, exp_jump, exp_yell}) begin
                $display("FAIL: %0s  -> L R J Y = %b%b%b%b, expected %b%b%b%b",
                         what, left, right, jump, yell,
                         exp_left, exp_right, exp_jump, exp_yell);
                errors = errors + 1;
            end
            else
                $display("ok:   %0s", what);
        end
    endtask

    // print every byte the controller delivers
    always @(posedge CLOCK_50)
        if (received_data_en)
            $display("      byte received: %h", received_data);

    initial begin
        repeat (10) @(posedge CLOCK_50);
        reset = 1'b0;
        #100000;

        check(0,0,0,0, "idle, nothing pressed");

        // --- A key: make code 1C, repeats while held, break = F0 1C ---
        send_byte(8'h1C);                    check(1,0,0,0, "A pressed -> left");
        send_byte(8'h1C);                    check(1,0,0,0, "A typematic repeat -> still left");
        send_byte(8'h23);                    check(1,1,0,0, "D pressed too -> left + right");
        send_byte(8'hF0); send_byte(8'h1C);  check(0,1,0,0, "A released (F0 1C) -> only right");
        send_byte(8'hF0); send_byte(8'h23);  check(0,0,0,0, "D released (F0 23)");

        // --- extended keys: E0 prefix ---
        send_byte(8'hE0); send_byte(8'h74);                    check(0,1,0,0, "Right arrow (E0 74) -> right");
        send_byte(8'hE0); send_byte(8'hF0); send_byte(8'h74);  check(0,0,0,0, "Right arrow released (E0 F0 74)");

        // --- jump ---
        send_byte(8'h29);                    check(0,0,1,0, "Space -> jump");
        send_byte(8'hF0); send_byte(8'h29);  check(0,0,0,0, "Space released");
        send_byte(8'hE0); send_byte(8'h75);                    check(0,0,1,0, "Up arrow (E0 75) -> jump");
        send_byte(8'hE0); send_byte(8'hF0); send_byte(8'h75);  check(0,0,0,0, "Up arrow released");

        // --- bytes that must be ignored ---
        send_byte(8'hAA); send_byte(8'hFA);  check(0,0,0,0, "AA and FA are ignored");
        send_byte(8'h6B);                    check(0,0,0,0, "keypad 4 (6B, no E0) is NOT left arrow");
        send_byte(8'hF0); send_byte(8'h6B);  check(0,0,0,0, "its release is harmless");

        // --- yell ---
        send_byte(8'h35);                    check(0,0,0,1, "Y -> yell");
        send_byte(8'hF0); send_byte(8'h35);  check(0,0,0,0, "Y released");

        $display("=====================================");
        if (errors == 0) $display("PASS: all PS/2 checks passed");
        else             $display("FAIL: %0d error(s)", errors);
        $display("=====================================");
        $stop;
    end

    // watchdog
    initial begin
        #200_000_000;
        $display("FAIL: simulation timeout");
        $stop;
    end

endmodule