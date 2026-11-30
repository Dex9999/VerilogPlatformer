module score_counter #(
    parameter TICK_CLKS = 50_000_000 // Default 1s at 50 MHz; overridden by tb
)(
    input  wire       clock,
    input  wire       resetn,
    input  wire       in_idle,
    input  wire       in_play,
    output reg  [3:0] sd0, // Ones
    output reg  [3:0] sd1, // Tens
    output reg  [3:0] sd2, // Hundreds
    output reg  [3:0] sd3  // Thousands
);

    // Width sized to support large synthesis parameters (e.g., 50 MHz)
    reg [31:0] tick_cnt;

    always @(posedge clock) begin
        if (!resetn || in_idle) begin
            tick_cnt <= 32'd0;
            sd0      <= 4'd0;
            sd1      <= 4'd0;
            sd2      <= 4'd0;
            sd3      <= 4'd0;
        end else if (in_play) begin
            if (tick_cnt == TICK_CLKS - 1) begin
                tick_cnt <= 32'd0;
                
                // Increment 4-digit BCD with saturation at 9999
                if (sd0 == 4'd9 && sd1 == 4'd9 && sd2 == 4'd9 && sd3 == 4'd9) begin
                    // Hold at 9999
                    sd0 <= 4'd9;
                    sd1 <= 4'd9;
                    sd2 <= 4'd9;
                    sd3 <= 4'd9;
                end else if (sd0 == 4'd9) begin
                    sd0 <= 4'd0;
                    if (sd1 == 4'd9) begin
                        sd1 <= 4'd0;
                        if (sd2 == 4'd9) begin
                            sd2 <= 4'd0;
                            sd3 <= sd3 + 4'd1;
                        end else begin
                            sd2 <= sd2 + 4'd1;
                        end
                    end else begin
                        sd1 <= sd1 + 4'd1;
                    end
                end else begin
                    sd0 <= sd0 + 4'd1;
                end
            end else begin
                tick_cnt <= tick_cnt + 32'd1;
            end
        end
        // When !in_idle && !in_play (Game Over), all registers hold their values
    end

endmodule


module hex7seg (
    input  wire [3:0] hex,
    output reg  [6:0] seg // Active-low segments: {g, f, e, d, c, b, a}
);

    always @(*) begin
        case (hex)
            4'd0:    seg = 7'b1000000; // 0
            4'd1:    seg = 7'b1111001; // 1
            4'd2:    seg = 7'b0100100; // 2
            4'd3:    seg = 7'b0110000; // 3
            4'd4:    seg = 7'b0011001; // 4
            4'd5:    seg = 7'b0010010; // 5
            4'd6:    seg = 7'b0000010; // 6
            4'd7:    seg = 7'b1111000; // 7
            4'd8:    seg = 7'b0000000; // 8
            4'd9:    seg = 7'b0010000; // 9
            default: seg = 7'b1111111; // Blank for 10-15
        endcase
    end

endmodule