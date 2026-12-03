`default_nettype none


module platformer(CLOCK_50, KEY, SW, LEDR, VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N, VGA_CLK,
                  PS2_CLK, PS2_DAT,
                  AUD_ADCDAT, AUD_BCLK, AUD_ADCLRCK, AUD_DACLRCK, AUD_XCK, AUD_DACDAT,
                  FPGA_I2C_SCLK, FPGA_I2C_SDAT,
						HEX0, HEX1, HEX2, HEX3, HEX4, HEX5);

    parameter RESOLUTION = "160x120"; // options: "640x480" "320x240" "160x120"
    parameter COLOR_DEPTH = 3;        // 9 6 3
    parameter nX = 8;
    parameter nY = 7;
	 
	 // random bits for platform respawn
	reg [15:0] lfsr = 16'hACE1;     // must never be 0
	always @(posedge CLOCK_50)
		 lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
	wire [5:0] rnd = lfsr[5:0];

    //keyboard
    inout wire PS2_CLK;
    inout wire PS2_DAT;

    // scene layout
    parameter YSCREEN = 120;
    parameter GROUND_HEIGHT = 8;
    parameter BG_COLOR = 3'b001; // blue bg
    parameter GROUND_COLOR = 3'b110;

    parameter PLAT_COLOR = 3'b011;   // cyan (only used by scene_color for the ground "platform")

    localparam GROUND_Y = YSCREEN - GROUND_HEIGHT;   // first ground row (112)
    localparam PLAYER_Y = GROUND_Y - 1 - 6;          // sprite is 13 tall, centred on Y -> bottom row = Y + 6

    localparam NPLAT = 1;
    localparam PLAT_H = 3;
    localparam [7:0] GROUND_Y8 = YSCREEN - GROUND_HEIGHT;
    localparam [NPLAT*8-1:0] PLAT_X0 = 8'd0;
    localparam [NPLAT*8-1:0] PLAT_X1 = 8'd159;
    localparam [NPLAT*8-1:0] PLAT_Y  = GROUND_Y8;

    // moving platforms
    localparam NPL = 5;
    parameter  PLAT_KK = 21;                     // platform & ground speed: smaller = faster
    localparam PLAT_END = YSCREEN;

    localparam NDP = NPL + 1;                 // 5 platforms + ground

    wire [NDP*8-1:0] dp_x0, dp_x1;
    wire [NDP*7-1:0] dp_y;

    genvar g;
    generate
        for (g = 0; g < NPL; g = g + 1) begin : DP
            assign dp_x0[g*8 +: 8] = mp_ox[g*8 +: 8];
            assign dp_x1[g*8 +: 8] = mp_ox[g*8 +: 8] + 8'd19;   // 20 wide
            assign dp_y [g*7 +: 7] = mp_oy[g*7 +: 7];
        end
    endgenerate
    assign dp_x0[NPL*8 +: 8] = 8'd0;
    assign dp_x1[NPL*8 +: 8] = 8'd159;
    assign dp_y [NPL*7 +: 7] = gr_obj_y;

    // birds
    parameter BIRD_KK = 19;                      // bird speed: smaller = faster
    localparam [6:0] BIRD_L_Y = 7'd75;
    localparam [6:0] BIRD_R_Y = 7'd45;

    // wall
    parameter WALL_KK = 22;                      // wall speed: smaller = faster (22 = about 10 s to cross, platforms are 21)
    localparam WALL_W = 160;                     // full screen width: no gap
    localparam WALL_H = 4;

    input wire [3:0] KEY;
    input wire [9:0] SW;
    output wire [9:0] LEDR;
    input wire CLOCK_50;

    output wire [7:0] VGA_R;
    output wire [7:0] VGA_G;
    output wire [7:0] VGA_B;
    output wire VGA_HS;
    output wire VGA_VS;
    output wire VGA_BLANK_N;
    output wire VGA_SYNC_N;
    output wire VGA_CLK;

    //audio ports
    input  wire AUD_ADCDAT;        // serial audio data FROM the codec's ADC (the mic)
	 inout  wire AUD_BCLK;          // bit clock (the codec generates it)
	 inout  wire AUD_ADCLRCK;       // left/right select for the ADC data
	 inout  wire AUD_DACLRCK;       // left/right select for the DAC data (unused)
	 output wire AUD_XCK;           // master clock to the codec (made inside Audio_Controller)
	 output wire AUD_DACDAT;        // serial data TO the codec (speaker, unused)
	 output wire FPGA_I2C_SCLK;     // I2C clock used by avconf
	 inout  wire FPGA_I2C_SDAT;     // I2C data used by avconf
	 
	 output wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4 ,HEX5;


    //player x,y to stop overwrites
    wire [7:0] pl_x;
    wire [6:0] pl_y;

    // synchronize reset to stop random pixels bug
    reg [1:0] rst_s;
    always @(posedge CLOCK_50)
        rst_s <= {rst_s[0], KEY[0]};

    wire Resetn = rst_s[1];     // active low, synchronous

    //keyboard
    wire [7:0] ps2_byte;  // last byte received
    wire       ps2_byte_en; // pulse when new byte

    // audio chain for microphone
    wire        audio_in_available; // high when samples are waiting in the queue
    wire [32:1] left_channel_audio_in;
    wire [32:1] right_channel_audio_in;
    wire        audio_out_allowed;
    wire        read_audio_in = audio_in_available;

    avconf #(.USE_MIC_INPUT(1)) AVC (
        .CLOCK_50(CLOCK_50),
        .reset(~Resetn),
        .FPGA_I2C_SCLK(FPGA_I2C_SCLK),
        .FPGA_I2C_SDAT(FPGA_I2C_SDAT));

    Audio_Controller AC (
        .CLOCK_50(CLOCK_50),
        .reset(~Resetn),
        .clear_audio_in_memory(1'b0),
        .read_audio_in(read_audio_in),
        .clear_audio_out_memory(1'b0),
        .left_channel_audio_out(32'd0), // we don't play any sound
        .right_channel_audio_out(32'd0),
        .write_audio_out(1'b0),
        .AUD_ADCDAT(AUD_ADCDAT),
        .AUD_BCLK(AUD_BCLK),
        .AUD_ADCLRCK(AUD_ADCLRCK),
        .AUD_DACLRCK(AUD_DACLRCK),
        .left_channel_audio_in(left_channel_audio_in),
        .right_channel_audio_in(right_channel_audio_in),
        .audio_in_available(audio_in_available),
        .audio_out_allowed(audio_out_allowed),
        .AUD_XCK(AUD_XCK),
        .AUD_DACDAT(AUD_DACDAT));

    wire yell_mic;
    wire [9:0] mic_level;

    yell_detect YELL (
        .clock(CLOCK_50),
        .resetn(Resetn),
        .sample_valid(read_audio_in & audio_in_available),
        .sample(left_channel_audio_in[32:17]),
        .yell(yell_mic),
        .level(mic_level));
		  
	assign LEDR = mic_level; //see volume on LEDs!

    PS2_Controller PS2 (
        .CLOCK_50(CLOCK_50),
        .reset(~Resetn),
        .the_command(8'h00),
        .send_command(1'b0),
        .PS2_CLK(PS2_CLK),
        .PS2_DAT(PS2_DAT),
        .command_was_sent(),
        .error_communication_timed_out(),
        .received_data(ps2_byte),
        .received_data_en(ps2_byte_en));

    wire kb_left, kb_right, kb_jump;

    ps2_keys KEYS (
        .clock(CLOCK_50),
        .reset(~Resetn),
        .received_data(ps2_byte),
        .received_data_en(ps2_byte_en),
        .left(kb_left),
        .right(kb_right),
        .jump(kb_jump));

    // main game scene signals
    wire [nX-1:0] sc_x;
    wire [nY-1:0] sc_y;
    wire [COLOR_DEPTH-1:0] sc_color;
    wire sc_write, sc_done;

    //main FSM

    localparam [1:0] IDLE      = 2'd0,
                     GAME_ON   = 2'd1,
                     GAME_OVER = 2'd2;

    wire player_fell;
    wire bird_hit;
    wire wall_hit;                         // WALL: driven in the collision section below
    wire start       = ~KEY[2] | kb_jump;
    wire death       = sc_done & (player_fell | bird_hit | wall_hit | SW[1]);  // SW[1] = fake death for testing

    reg [1:0] y_Q, Y_D;

    always @ (*)
        case (y_Q)
            IDLE:  if (start) Y_D = GAME_ON; else Y_D = IDLE;

            GAME_ON:  if (!death) Y_D = GAME_ON;
                else Y_D = GAME_OVER;

            GAME_OVER: Y_D = GAME_OVER;

            default: Y_D = IDLE;
        endcase

    reg in_idle, in_play, in_over;
    always @ (*)
    begin
        in_idle = 1'b0; in_play = 1'b0; in_over = 1'b0;

        case (y_Q)
            IDLE:      in_idle = 1'b1;
            GAME_ON:   in_play = 1'b1;
            GAME_OVER: in_over = 1'b1;
        endcase
    end

    always @(posedge CLOCK_50)
        if (Resetn == 0)
            y_Q <= IDLE;
        else
            y_Q <= Y_D;

    reg [16:0] idle_cnt;

    always @(posedge CLOCK_50)
        if (!in_idle || !sc_done)
            idle_cnt <= 17'd0;
        else if (!idle_cnt[16])
            idle_cnt <= idle_cnt + 1'b1;

    wire show_frame = in_idle & sc_done & ~idle_cnt[16];
    wire run_objects = in_play | show_frame;

    wire scene_resetn    = Resetn & (in_idle | in_play);
    wire bird_resetn     = Resetn & run_objects & sc_done;
    wire player_resetn   = Resetn & run_objects & sc_done;
    wire platform_resetn = Resetn & run_objects & sc_done;
    wire ground_resetn   = Resetn & run_objects & sc_done;

    scene_draw #(.GROUND_Y(GROUND_Y), .BG_COLOR(BG_COLOR), .GROUND_COLOR(GROUND_COLOR),
                 .PLAT_COLOR(PLAT_COLOR), .NPLAT(NPLAT), .PLAT_H(PLAT_H),
                 .PLAT_X0(PLAT_X0), .PLAT_X1(PLAT_X1), .PLAT_Y(PLAT_Y)) SCENE
        (CLOCK_50, scene_resetn, sc_x, sc_y, sc_color, sc_write, sc_done);

    // game over screen
    wire [nX-1:0] go_x;
    wire [nY-1:0] go_y;
    wire [COLOR_DEPTH-1:0] go_color;
    wire go_write, go_done;

    game_over GO (CLOCK_50, Resetn, in_over, go_x, go_y, go_color, go_write, go_done);

    // bus arbiter
    // bit 0 = player, 1 = bird left, 2 = bird right, 3..7 = platforms 0-4, 8 = ground, 9 = wall
    wire player_req, bl_req, br_req, gr_req, wall_req;
    wire [NPL-1:0] mp_req;
    wire [NPL+4:0] arb_req, arb_gnt;
    assign arb_req = {wall_req, gr_req, mp_req, br_req, bl_req, player_req};

    wire player_gnt = arb_gnt[0];
    wire bl_gnt     = arb_gnt[1];
    wire br_gnt     = arb_gnt[2];
    wire [NPL-1:0] mp_gnt = arb_gnt[NPL+2:3];
    wire gr_gnt     = arb_gnt[NPL+3];
    wire wall_gnt   = arb_gnt[NPL+4];

    vga_arbiter #(.N(NPL+5)) ARB (CLOCK_50, Resetn, arb_req, arb_gnt);

    // Bird LEFT
    wire [7:0] bl_x;
    wire [6:0] bl_y;
    wire [2:0] bl_color;
    wire bl_write, bl_done, bl_busy, bl_start;
    wire [nX-1:0] bl_obj_x;
    wire [nY-1:0] bl_obj_y;

    spawn_timer #(.N(29), .INIT(29'h10000000)) BL_TIMER (CLOCK_50, bird_resetn, bl_busy, bl_start);

    bird_left #(.KK(BIRD_KK), .sky_color(BG_COLOR), .GROUND_Y(GROUND_Y),
                .GROUND_COLOR(GROUND_COLOR), .PLAT_COLOR(PLAT_COLOR),
                .NPLAT(NPLAT), .PLAT_H(PLAT_H),
                .PLAT_X0(PLAT_X0), .PLAT_X1(PLAT_X1), .PLAT_Y(PLAT_Y)) BIRD_L (
        bird_resetn, CLOCK_50, bl_gnt, bl_req, bl_x, bl_y, bl_color, bl_write,
        bl_start, bl_done, bl_busy, BIRD_L_Y, bl_obj_x, bl_obj_y, pl_x, pl_y);

    // Bird RIGHT
    wire [7:0] br_x;
    wire [6:0] br_y;
    wire [2:0] br_color;
    wire br_write, br_done, br_busy, br_start;
    wire [nX-1:0] br_obj_x;
    wire [nY-1:0] br_obj_y;

    spawn_timer #(.N(29), .INIT(29'h00000000)) BR_TIMER (CLOCK_50, bird_resetn, br_busy, br_start);

    bird_right #(.KK(BIRD_KK), .sky_color(BG_COLOR), .GROUND_Y(GROUND_Y),
                 .GROUND_COLOR(GROUND_COLOR), .PLAT_COLOR(PLAT_COLOR),
                 .NPLAT(NPLAT), .PLAT_H(PLAT_H),
                 .PLAT_X0(PLAT_X0), .PLAT_X1(PLAT_X1), .PLAT_Y(PLAT_Y)) BIRD_R (
        bird_resetn, CLOCK_50, br_gnt, br_req, br_x, br_y, br_color, br_write,
        br_start, br_done, br_busy, BIRD_R_Y, br_obj_x, br_obj_y, pl_x, pl_y);

    // 5 looping platforms
    wire [NPL*8-1:0] mp_x;
    wire [NPL*7-1:0] mp_y;
    wire [NPL*3-1:0] mp_color;
    wire [NPL-1:0]   mp_write;
    wire [NPL*8-1:0] mp_ox;
    wire [NPL*7-1:0] mp_oy;

    plat_loop #(.X_POS(8'd70),  .Y_INIT(7'd99), .KK(PLAT_KK), .sky_color(BG_COLOR), .Y_END(PLAT_END)) MP0
		 (platform_resetn, CLOCK_50, mp_gnt[0], mp_req[0], mp_x[7:0],   mp_y[6:0],   mp_color[2:0],   mp_write[0], pl_x, pl_y, mp_ox[7:0],   mp_oy[6:0],   mp_ox[39:32], rnd);
	 plat_loop #(.X_POS(8'd124), .Y_INIT(7'd51), .KK(PLAT_KK), .sky_color(BG_COLOR), .Y_END(PLAT_END)) MP1
		 (platform_resetn, CLOCK_50, mp_gnt[1], mp_req[1], mp_x[15:8],  mp_y[13:7],  mp_color[5:3],   mp_write[1], pl_x, pl_y, mp_ox[15:8],  mp_oy[13:7],  mp_ox[23:16], rnd);
	 plat_loop #(.X_POS(8'd100), .Y_INIT(7'd75), .KK(PLAT_KK), .sky_color(BG_COLOR), .Y_END(PLAT_END)) MP2
	 	 (platform_resetn, CLOCK_50, mp_gnt[2], mp_req[2], mp_x[23:16], mp_y[20:14], mp_color[8:6],   mp_write[2], pl_x, pl_y, mp_ox[23:16], mp_oy[20:14], mp_ox[7:0],   rnd);
	 plat_loop #(.X_POS(8'd98),  .Y_INIT(7'd27), .KK(PLAT_KK), .sky_color(BG_COLOR), .Y_END(PLAT_END)) MP3
		 (platform_resetn, CLOCK_50, mp_gnt[3], mp_req[3], mp_x[31:24], mp_y[27:21], mp_color[11:9],  mp_write[3], pl_x, pl_y, mp_ox[31:24], mp_oy[27:21], mp_ox[15:8],  rnd);
	 plat_loop #(.X_POS(8'd72),  .Y_INIT(7'd3),  .KK(PLAT_KK), .sky_color(BG_COLOR), .Y_END(PLAT_END)) MP4
		 (platform_resetn, CLOCK_50, mp_gnt[4], mp_req[4], mp_x[39:32], mp_y[34:28], mp_color[14:12], mp_write[4], pl_x, pl_y, mp_ox[39:32], mp_oy[34:28], mp_ox[31:24], rnd);
    
	 // falling ground
    wire [7:0] gr_x;
    wire [6:0] gr_y;
    wire [2:0] gr_color;
    wire gr_write, gr_done;
    wire [6:0] gr_obj_y;

    ground_fall #(.KK(PLAT_KK), .Y_START(GROUND_Y), .YSCREEN(YSCREEN), .sky_color(BG_COLOR)) GROUND
        (ground_resetn, CLOCK_50, gr_gnt, gr_req, gr_x, gr_y, gr_color, gr_write, gr_done, gr_obj_y, pl_x, pl_y);

    // WALL: starts about 10.7 s after the first bird launches, then every ~10.7 s. Full screen width, no gap.
    wire [7:0] wall_x;
    wire [6:0] wall_y;
    wire [2:0] wall_color;
    wire wall_write, wall_done, wall_busy, wall_start, wall_dying;
    wire [7:0] wall_obj_x;
    wire [6:0] wall_obj_y;

    reg birds_started;
    always @(posedge CLOCK_50)
        if (!bird_resetn)
            birds_started <= 1'b0;
        else if (bl_start | br_start)
            birds_started <= 1'b1;

    wire wall_resetn = bird_resetn & birds_started;

    spawn_timer #(.N(29), .INIT(29'h0)) WALL_TIMER (CLOCK_50, wall_resetn, wall_busy, wall_start);

    reg kill_latch; // add latch so short yells count 

	 always @(posedge CLOCK_50)
    if (!wall_resetn || !wall_busy)
        kill_latch <= 1'b0;                  
    else if (yell_mic | SW[3])
        kill_latch <= 1'b1;  // link yell input to wall breaking
	
	wire wall_kill = kill_latch;

    wall #(.KK(WALL_KK), .XDIM(WALL_W), .sky_color(BG_COLOR), .GROUND_COLOR(GROUND_COLOR), .NPL(NPL)) WALL_INST (
        wall_resetn, CLOCK_50, wall_gnt, wall_req, wall_x, wall_y, wall_color, wall_write,
        wall_start, wall_done, wall_busy, 8'd0, 7'd0, wall_obj_x, wall_obj_y,
        pl_x, pl_y, wall_kill, wall_dying, mp_ox, mp_oy, gr_obj_y);

    // player
    wire [7:0] player_x;
    wire [6:0] player_y;
    wire [2:0] player_color;
    wire player_write;

    player_object #(.YOFFSET(PLAYER_Y), .BG_COLOR(BG_COLOR), .GROUND_COLOR(GROUND_COLOR),
                .NDP(NDP), .YSCREEN(YSCREEN)) PLAYER_INST (
        .Resetn(player_resetn),
        .Clock(CLOCK_50),
        .key_right(~KEY[1] | kb_right),
        .key_left(~KEY[3] | kb_left),
        .yell_pressed(yell_mic | SW[2]),
        .jump_pressed(~KEY[2] | kb_jump),
        .gnt(player_gnt),
        .req(player_req),
        .VGA_x(player_x),
        .VGA_y(player_y),
        .VGA_color(player_color),
        .VGA_write(player_write),
        .obj_x(pl_x),
        .obj_y(pl_y),
        .dp_x0(dp_x0),
        .dp_x1(dp_x1),
        .dp_y(dp_y),
        .ground_y(gr_obj_y)
    );

    // collision + death
    localparam BIRD_W = 11;
    localparam BIRD_H = 7;
    localparam HB_IN  = 2;

    wire [8:0] plx = {1'b0, pl_x};
    wire [8:0] ply = {2'b00, pl_y};
    wire [8:0] blx = {1'b0, bl_obj_x};
    wire [8:0] bly = {2'b00, bl_obj_y};
    wire [8:0] brx = {1'b0, br_obj_x};
    wire [8:0] bry = {2'b00, br_obj_y};
    wire [8:0] wlx = {1'b0, wall_obj_x};
    wire [8:0] wly = {2'b00, wall_obj_y};

    wire hit_bl = bl_busy &&
        (plx + 5 >= blx + HB_IN) && (plx <= blx + (BIRD_W-1-HB_IN) + 5) &&
        (ply + 6 >= bly + HB_IN) && (ply <= bly + (BIRD_H-1-HB_IN) + 6);

    wire hit_br = br_busy &&
        (plx + 5 >= brx + HB_IN) && (plx <= brx + (BIRD_W-1-HB_IN) + 5) &&
        (ply + 6 >= bry + HB_IN) && (ply <= bry + (BIRD_H-1-HB_IN) + 6);

    assign bird_hit = hit_bl | hit_br;

    // WALL: solid box, ignored while a kill is active
    assign wall_hit = wall_busy && !wall_dying && !wall_kill &&
        (plx + 5 >= wlx) && (plx <= wlx + (WALL_W-1) + 5) &&
        (ply + 6 >= wly) && (ply <= wly + (WALL_H-1) + 6);

    wire [7:0] pl_bottom = {1'b0, pl_y} + 8'd6;
    assign player_fell = (pl_bottom >= YSCREEN - 1);


    // bus mux
    reg [7:0] arb_x;
    reg [6:0] arb_y;
    reg [2:0] arb_color;
    reg       arb_write;

    always @(*) begin
        arb_x     = 8'd0;
        arb_y     = 7'd0;
        arb_color = 3'd0;
        arb_write = 1'b0;

        if (player_gnt) begin
            arb_x = player_x;  arb_y = player_y;  arb_color = player_color;  arb_write = player_write;
        end
        else if (bl_gnt) begin
            arb_x = bl_x;  arb_y = bl_y;  arb_color = bl_color;  arb_write = bl_write;
        end
        else if (br_gnt) begin
            arb_x = br_x;  arb_y = br_y;  arb_color = br_color;  arb_write = br_write;
        end
        else if (mp_gnt[0]) begin
            arb_x = mp_x[7:0];  arb_y = mp_y[6:0];  arb_color = mp_color[2:0];  arb_write = mp_write[0];
        end
        else if (mp_gnt[1]) begin
            arb_x = mp_x[15:8];  arb_y = mp_y[13:7];  arb_color = mp_color[5:3];  arb_write = mp_write[1];
        end
        else if (mp_gnt[2]) begin
            arb_x = mp_x[23:16];  arb_y = mp_y[20:14];  arb_color = mp_color[8:6];  arb_write = mp_write[2];
        end
        else if (mp_gnt[3]) begin
            arb_x = mp_x[31:24];  arb_y = mp_y[27:21];  arb_color = mp_color[11:9];  arb_write = mp_write[3];
        end
        else if (mp_gnt[4]) begin
            arb_x = mp_x[39:32];  arb_y = mp_y[34:28];  arb_color = mp_color[14:12];  arb_write = mp_write[4];
        end
        else if (gr_gnt) begin
            arb_x = gr_x;  arb_y = gr_y;  arb_color = gr_color;  arb_write = gr_write;
        end
        else if (wall_gnt) begin
            arb_x = wall_x;  arb_y = wall_y;  arb_color = wall_color;  arb_write = wall_write;
        end
    end

	 
    wire sel_go    = in_over;
    wire sel_scene = (in_idle | in_play) & ~sc_done;

	 //first match drives vga
    wire [7:0] adp_x = sel_go ? go_x : (sel_scene ? sc_x : arb_x);
    wire [6:0] adp_y = sel_go ? go_y : (sel_scene ? sc_y : arb_y);
    wire [COLOR_DEPTH-1:0] adp_color = sel_go ? go_color : (sel_scene ? sc_color : arb_color);
    wire adp_write = sel_go ? go_write : (sel_scene ? sc_write : arb_write);

	 // scorekeeping clock
	localparam [22:0] TICK_CLKS = 23'd5000000;   // 0.1 s per point. Use 50000000 for 1 point per second

	reg [22:0] score_tick;
	reg [3:0]  sd0, sd1, sd2, sd3,sd4,sd5;               

	always @(posedge CLOCK_50)
		 if (!Resetn || in_idle) begin   
			  score_tick <= 23'd0;
			  sd0 <= 4'd0; sd1 <= 4'd0; sd2 <= 4'd0; sd3 <= 4'd0; sd4 <= 4'd0; sd5 <= 4'd0;
		 end
		 else if (in_play) begin // only count while alive, hold value for GAME_OVER 
			  if (score_tick == TICK_CLKS - 1) begin
					score_tick <= 23'd0;
					if (!(sd5 == 4'd9 && sd4 == 4'd9 && sd3 == 4'd9 && sd2 == 4'd9 && sd1 == 4'd9 && sd0 == 4'd9)) begin  // saturate at 9999
						 if (sd0 != 4'd9) sd0 <= sd0 + 1'b1;
						 else begin
							  sd0 <= 4'd0;
							  if (sd1 != 4'd9) sd1 <= sd1 + 1'b1;
							  else begin
									sd1 <= 4'd0;
									if (sd2 != 4'd9) sd2 <= sd2 + 1'b1;
								   else begin
										sd2 <= 4'd0;
										if (sd3 != 4'd9) sd3 <= sd3 + 1'b1;
										else begin
											sd3 <= 4'd0;
											if (sd4 != 4'd9) sd4 <= sd4 + 1'b1;
											else begin
												sd4 <= 4'd0;
												if (sd5 != 4'd9) sd5 <= sd5 + 1'b1;
												else begin
													sd5 <= sd5 + 1'b1;
												end
											end
									   end
										end
							  end
						 end
					end
			  end
			  else
					score_tick <= score_tick + 1'b1;
		 end

	hex7seg H0 (sd0, HEX0);
	hex7seg H1 (sd1, HEX1);
	hex7seg H2 (sd2, HEX2);
	hex7seg H3 (sd3, HEX3);
	hex7seg H4 (sd4, HEX4);
	hex7seg H5 (sd5, HEX5);
	
	 
    vga_adapter VGA (
            .resetn(Resetn),
            .clock(CLOCK_50),
            .color(adp_color),
            .x(adp_x),
            .y(adp_y),
            .write(adp_write),
            .VGA_R(VGA_R),
            .VGA_G(VGA_G),
            .VGA_B(VGA_B),
            .VGA_HS(VGA_HS),
            .VGA_VS(VGA_VS),
            .VGA_BLANK_N(VGA_BLANK_N),
            .VGA_SYNC_N(VGA_SYNC_N),
            .VGA_CLK(VGA_CLK));
        defparam VGA.RESOLUTION = RESOLUTION;
        defparam VGA.BACKGROUND_IMAGE = "./MIF/background.mif";
        defparam VGA.COLOR_DEPTH = COLOR_DEPTH;

endmodule

//control access of VGA
module vga_arbiter (clock, resetn, req, gnt);
    parameter N = 8;
    input wire clock, resetn;
    input wire [N-1:0] req;
    output wire [N-1:0] gnt;

    reg [N-1:0] owner;

    wire [N-1:0] pick = req & (~req + 1'b1);

    always @(posedge clock)
        if (!resetn)
            owner <= {N{1'b0}};
        else if (|(owner & req))
            owner <= owner;
        else
            owner <= pick;

    assign gnt = owner;
endmodule

//erase without damaging platforms
module scene_color (x, y, color);
    parameter GROUND_Y     = 112;
    parameter BG_COLOR     = 3'b000;
    parameter GROUND_COLOR = 3'b110;
    parameter PLAT_COLOR   = 3'b011;
    parameter NPLAT  = 5;
    parameter PLAT_H = 3;
    parameter [NPLAT*8-1:0] PLAT_X0 = 0;
    parameter [NPLAT*8-1:0] PLAT_X1 = 0;
    parameter [NPLAT*8-1:0] PLAT_Y  = 0;

    input  wire [7:0] x;
    input  wire [6:0] y;
    output wire [2:0] color;

    wire [NPLAT*8-1:0] pX0 = PLAT_X0;
    wire [NPLAT*8-1:0] pX1 = PLAT_X1;
    wire [NPLAT*8-1:0] pY  = PLAT_Y;

    integer i;
    reg hit;
    always @(*) begin
        hit = 1'b0;
        for (i = 0; i < NPLAT; i = i + 1)
            if (x >= pX0[i*8 +: 8] && x <= pX1[i*8 +: 8] &&
                y >= pY[i*8 +: 8] && y < pY[i*8 +: 8] + PLAT_H)
                hit = 1'b1;
    end

    assign color = (y >= GROUND_Y) ? GROUND_COLOR : (hit ? PLAT_COLOR : BG_COLOR);
endmodule

module scene_draw (clock, resetn, x, y, color, write, done);
    parameter GROUND_Y = 112;
    parameter BG_COLOR = 3'b000;
    parameter GROUND_COLOR = 3'b110;
    parameter PLAT_COLOR   = 3'b011;
    parameter NPLAT  = 5;
    parameter PLAT_H = 3;
    parameter [NPLAT*8-1:0] PLAT_X0 = 0;
    parameter [NPLAT*8-1:0] PLAT_X1 = 0;
    parameter [NPLAT*8-1:0] PLAT_Y  = 0;

    input wire clock, resetn;
    output reg [7:0] x;
    output reg [6:0] y;
    output wire [2:0] color;
    output wire write;
    output reg done;

    always @(posedge clock)
    begin
        if (resetn == 0)
        begin
            x <= 8'd0;
            y <= 7'd0;
            done <= 1'b0;
        end
        else if (done == 0)
        begin
            if (x == 8'd159)
            begin
                x <= 8'd0;
                if (y == 7'd119)
                    done <= 1'b1;
                else
                    y <= y + 1'b1;
            end
            else
                x <= x + 1'b1;
        end
    end

    scene_color #(.GROUND_Y(GROUND_Y), .BG_COLOR(BG_COLOR), .GROUND_COLOR(GROUND_COLOR),
                  .PLAT_COLOR(PLAT_COLOR), .NPLAT(NPLAT), .PLAT_H(PLAT_H),
                  .PLAT_X0(PLAT_X0), .PLAT_X1(PLAT_X1), .PLAT_Y(PLAT_Y)) SC (x, y, color);

    assign write = ~done & resetn;
endmodule

module game_over (clock, resetn, start, x, y, color, write, done);

    input wire clock, resetn, start;
    output reg [7:0] x;
    output reg [6:0] y;
    output wire [2:0] color;
    output wire write;
    output reg done;


    always@(posedge clock)
    begin
        if(resetn == 0 || start == 0)
        begin
            x <= 8'd0;
            y <= 7'd0;
            done <= 0;
        end
        else if(done == 0)
        begin
            if(x == 8'd159)
            begin
                x <= 0;
                if(y == 7'd119)
                    done <= 1;
                else
                    y <= y + 1;
            end
            else
                x <= x + 1;
        end
    end


    wire letter;

	 //40 by 30 grid 
    wire [5:0] cx = x[7:2];
    wire [4:0] cy = y[6:2];


    assign letter =
    // G
    (cy == 5 && cx >= 7 && cx <= 11) || (cx == 7 && cy >= 6 && cy <= 11) || (cy == 11 && cx >= 8 && cx <= 11)
    || (cx == 11 && cy >= 9 && cy <= 10) || (cy == 8 && cx >= 9 && cx <= 11)
    // A
    || (cy == 5 && cx >= 15 && cx <= 17) || (cx == 14 && cy >= 6 && cy <= 11)
    || (cx == 18 && cy >= 6 && cy <= 11) || (cy == 8 && cx >= 14 && cx <= 18)
    // M
    || (cx == 21 && cy >= 5 && cy <= 11) || (cx == 25 && cy >= 5 && cy <= 11)
    || (cy == 6 && cx == 22) || (cy == 6 && cx == 24) || (cy == 7 && cx == 23)
    // E
    || (cx == 28 && cy >= 5 && cy <= 11) || (cy == 5 && cx >= 28 && cx <= 32)
    || (cy == 8 && cx >= 28 && cx <= 30) || (cy == 11 && cx >= 28 && cx <= 32)
    // O
    || (cy == 17 && cx >= 8 && cx <= 10) || (cx == 7 && cy >= 18 && cy <= 22)
    || (cx == 11 && cy >= 18 && cy <= 22) || (cy == 23 && cx >= 8 && cx <= 10)
    // V
    || (cx == 14 && cy >= 17 && cy <= 20) || (cx == 18 && cy >= 17 && cy <= 20)
    || (cx == 15 && cy >= 21 && cy <= 22) || (cx == 17 && cy >= 21 && cy <= 22)
    || (cy == 23 && cx == 16)
    // E
    || (cx == 21 && cy >= 17 && cy <= 23) || (cy == 17 && cx >= 21 && cx <= 25)
    || (cy == 20 && cx >= 21 && cx <= 23) || (cy == 23 && cx >= 21 && cx <= 25)
    // R
    || (cx == 28 && cy >= 17 && cy <= 23) || (cy == 17 && cx >= 28 && cx <= 31)
    || (cx == 32 && cy >= 18 && cy <= 19) || (cy == 20 && cx >= 28 && cx <= 31)
    || (cy == 21 && cx == 31) || (cx == 32 && cy >= 22 && cy <= 23);

    assign write = ~done & start & resetn;

    assign color = letter ? 3'b111 : 3'b000;

endmodule


module bird_left (resetn, clock, gnt, req, VGA_x, VGA_y, VGA_color, VGA_write, start, done, busy, y_in, obj_x, obj_y, avoid_x, avoid_y);
    parameter RESOLUTION = "160x120";
    parameter nX = 8;
    parameter nY = 7;
    parameter COLOR_DEPTH = 3;
    parameter XSCREEN = 160;
    parameter YSCREEN = 120;
    parameter XDIM = 11, YDIM = 7;
    parameter sky_color = 3'b001;
    parameter KK = 24;

    parameter GROUND_Y     = 112;
    parameter GROUND_COLOR = 3'b110;
    parameter PLAT_COLOR   = 3'b011;
    parameter NPLAT  = 5;
    parameter PLAT_H = 3;
    parameter [NPLAT*8-1:0] PLAT_X0 = 0;
    parameter [NPLAT*8-1:0] PLAT_X1 = 0;
    parameter [NPLAT*8-1:0] PLAT_Y  = 0;

    parameter A = 4'b0000,
              B = 4'b0001,
              C = 4'b0010,
              D = 4'b0011,
              E = 4'b0100,
              F = 4'b0101,
              G = 4'b0110,
              H = 4'b0111,
              I = 4'b1000,
              J = 4'b1001,
              K = 4'b1010,
              L = 4'b1011,
              M = 4'b1100,
              N = 4'b1101;

    input wire gnt;
    output reg req;
    input wire start;
    input wire [nY-1:0] y_in;
    output wire busy;
    output wire [nX-1:0] obj_x;
    output wire [nY-1:0] obj_y;
    output reg done;
    input wire resetn, clock;
    output wire [7:0] VGA_x;
    output wire [6:0] VGA_y;
    output wire [2:0] VGA_color;
    output wire VGA_write;

    input wire [7:0] avoid_x;
    input wire [6:0] avoid_y;

    wire [7:0] X, XC, X0;
    wire [6:0] Y, YC, Y0;
    wire [KK-1:0] slow;

    reg Lx, Ly, Ex, Lxc, Lyc, Exc, Eyc;
    wire sync;
    reg erase;
    reg [3:0] y_Q, Y_D;
    reg write;

    wire is_yellow = (XC == 0 && YC == 4) || (XC == 1 && YC >= 3 && YC <= 4);
    wire is_black = (XC == 2 && YC == 3);
    wire is_white = ( YC == 0 && XC >= 7 && XC <= 9 )
                    || ( YC == 1 && XC >= 6 && XC <= 8 )
                    || ( YC == 2 && ((XC >= 2 && XC <= 3) || (XC >= 5 && XC <= 7)) )
                    || ( YC == 3 && XC >= 3 && XC <= 10 )
                    || ( YC == 4 && XC >= 2 && XC <= 9 )
                    || ( YC == 5 && XC >= 3 && XC <= 7 )
                    || ( YC == 6 && XC >= 4 && XC <= 6 );

    wire px_solid = is_white | is_yellow | is_black;
    wire [2:0] px_color = is_yellow ? 3'b110 : is_black ? 3'b000 : 3'b111;


    assign X0 = XSCREEN - XDIM;
    assign Y0 = y_in;

    assign busy  = (y_Q != A);
    assign obj_x = X;
    assign obj_y = Y;


    wire [7:0] px = X + XC;
    wire [6:0] py = Y + YC;
    assign VGA_x = px;
    assign VGA_y = py;

    wire [2:0] scene_px;
    scene_color #(.GROUND_Y(GROUND_Y), .BG_COLOR(sky_color), .GROUND_COLOR(GROUND_COLOR),
                  .PLAT_COLOR(PLAT_COLOR), .NPLAT(NPLAT), .PLAT_H(PLAT_H),
                  .PLAT_X0(PLAT_X0), .PLAT_X1(PLAT_X1), .PLAT_Y(PLAT_Y)) SCN (px, py, scene_px);
    assign VGA_color = erase ? scene_px : px_color;

    wire signed [9:0] spx = {2'b00, px};
    wire signed [9:0] spy = {3'b000, py};
    wire signed [9:0] sax = {2'b00, avoid_x};
    wire signed [9:0] say = {3'b000, avoid_y};
    wire in_player = (spx >= sax - 5) && (spx <= sax + 5) &&
                     (spy >= say - 6) && (spy <= say + 6);

    assign VGA_write = write & ~in_player;


    UpDn_count U2 (X0, clock, resetn, Ex, Lx, 1'b0, X);
        defparam U2.n = nX;

    UpDn_count U1 (Y0, clock, resetn, 1'b0, Ly, 1'b0, Y);
        defparam U1.n = nY;

    UpDn_count U3 ({nX{1'b0}}, clock, resetn, Exc, Lxc, 1'b1, XC);
        defparam U3.n = nX;

    UpDn_count U4 ({nY{1'b0}}, clock, resetn, Eyc, Lyc, 1'b1, YC);
        defparam U4.n = nY;

    Up_count U6 (clock, resetn, slow);
        defparam U6.n = KK;
    assign sync = (slow == {KK{1'b1}});

    always @ (*)
        case (y_Q)
            A:  if (start) Y_D = N; else Y_D = A;

            N:  if (!gnt) Y_D = N;
                else Y_D = B;

            B:  if (XC != XDIM-1) Y_D = B;
                else Y_D = C;
            C:  if (YC != YDIM-1) Y_D = B;
                else Y_D = D;

            D:  if (!sync) Y_D = D;
                else Y_D = E;
            E:  if (!gnt) Y_D = E;
                else Y_D = F;

            F:  if (XC != XDIM-1) Y_D = F;
                else Y_D = G;
            G:  if (YC != YDIM-1) Y_D = F;
                else Y_D = H;

            H:  if (X == 0) Y_D = M;
            else Y_D = I;
            I:  Y_D = J;

            J:  if (XC != XDIM-1) Y_D = J;
                else Y_D = K;
            K:  if (YC != YDIM-1) Y_D = J;
                else Y_D = L;
            L:  Y_D = D;

            M: Y_D = A;

            default: Y_D = A;
        endcase

    always @ (*)
    begin
        Lx = 1'b0; Ly = 1'b0; Lxc = 1'b0; Lyc = 1'b0; Exc = 1'b0; Eyc = 1'b0; done = 1'b0;
        erase = 1'b0; write = 1'b0; Ex = 1'b0; req = 1'b0;
        case (y_Q)
            A:  begin Lx = start; Ly = start; Lxc = 1'b1; Lyc = 1'b1; end

            N:  req = 1'b1;

            B:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            C:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            D:  Lyc = 1'b1;
            E:  req = 1'b1;

            F:  begin req = 1'b1; Exc = 1'b1; erase = 1'b1; write = 1'b1; end
            G:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            H:  begin req = 1'b1; Lyc = 1'b1; end

            I:  begin req = 1'b1; Ex = 1'b1; end

            J:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            K:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end
            L:  Lyc = 1'b1;

            M: begin done = 1'b1; end
        endcase
    end

    always @(posedge clock)
        if (resetn == 0)
            y_Q <= A;
        else
            y_Q <= Y_D;

endmodule

module UpDn_count (R, Clock, Resetn, E, L, UpDn, Q);
    parameter n = 8;
    input wire [n-1:0] R;
    input wire Clock, Resetn, E, L, UpDn;
    output reg [n-1:0] Q;

    always @ (posedge Clock)
        if (Resetn == 0)
            Q <= 0;
        else if (L == 1)
            Q <= R;
        else if (E)
            if (UpDn == 1)
                Q <= Q + 1'b1;
            else
                Q <= Q - 1'b1;
endmodule

module Up_count (Clock, Resetn, Q);
    parameter n = 8;
    input wire Clock, Resetn;
    output reg [n-1:0] Q;

    always @ (posedge Clock)
        if (Resetn == 0)
            Q <= 'b0;
        else
            Q <= Q + 1'b1;
endmodule

module bird_right (resetn, clock, gnt, req, VGA_x, VGA_y, VGA_color, VGA_write, start, done, busy, y_in, obj_x, obj_y, avoid_x, avoid_y);

    parameter RESOLUTION = "160x120";
    parameter nX = 8;
    parameter nY = 7;
    parameter COLOR_DEPTH = 3;
    parameter XSCREEN = 160;
    parameter YSCREEN = 120;
    parameter XDIM = 11, YDIM = 7;
    parameter sky_color = 3'b001;
    parameter KK = 24;

    parameter GROUND_Y     = 112;
    parameter GROUND_COLOR = 3'b110;
    parameter PLAT_COLOR   = 3'b011;
    parameter NPLAT  = 5;
    parameter PLAT_H = 3;
    parameter [NPLAT*8-1:0] PLAT_X0 = 0;
    parameter [NPLAT*8-1:0] PLAT_X1 = 0;
    parameter [NPLAT*8-1:0] PLAT_Y  = 0;

    parameter A = 4'b0000,
              B = 4'b0001,
              C = 4'b0010,
              D = 4'b0011,
              E = 4'b0100,
              F = 4'b0101,
              G = 4'b0110,
              H = 4'b0111,
              I = 4'b1000,
              J = 4'b1001,
              K = 4'b1010,
              L = 4'b1011,
              M = 4'b1100,
              N = 4'b1101;

    input wire gnt;
    output reg req;
    input wire start;
    input wire [nY-1:0] y_in;
    output wire busy;
    output wire [nX-1:0] obj_x;
    output wire [nY-1:0] obj_y;
    output reg done;
    input wire resetn, clock;
    output wire [7:0] VGA_x;
    output wire [6:0] VGA_y;
    output wire [2:0] VGA_color;
    output wire VGA_write;

    input wire [7:0] avoid_x;
    input wire [6:0] avoid_y;

    wire [7:0] X, XC, X0;
    wire [6:0] Y, YC, Y0;
    wire [KK-1:0] slow;

    reg Lx, Ly, Ex, Lxc, Lyc, Exc, Eyc;
    wire sync;
    reg erase;
    reg [3:0] y_Q, Y_D;
    reg write;

    wire is_yellow = (XC == 10 && YC == 4) || (XC == 9 && YC >= 3 && YC <= 4);
    wire is_black = (XC == 8 && YC == 3);
    wire is_white = ( YC == 0 && XC >= 1 && XC <= 3 )
                    || ( YC == 1 && XC >= 2 && XC <= 4 )
                    || ( YC == 2 && ((XC >= 3 && XC <= 5) || (XC >= 7 && XC <= 8)) )
                    || ( YC == 3 && XC >= 0 && XC <= 7 )
                    || ( YC == 4 && XC >= 1 && XC <= 8 )
                    || ( YC == 5 && XC >= 3 && XC <= 7 )
                    || ( YC == 6 && XC >= 4 && XC <= 6 );

    wire px_solid = is_white | is_yellow | is_black;
    wire [2:0] px_color = is_yellow ? 3'b110 : is_black ? 3'b000 : 3'b111;


    assign X0 = 8'd0;
    assign Y0 = y_in;

    assign busy  = (y_Q != A);
    assign obj_x = X;
    assign obj_y = Y;


    wire [7:0] px = X + XC;
    wire [6:0] py = Y + YC;
    assign VGA_x = px;
    assign VGA_y = py;

    wire [2:0] scene_px;
    scene_color #(.GROUND_Y(GROUND_Y), .BG_COLOR(sky_color), .GROUND_COLOR(GROUND_COLOR),
                  .PLAT_COLOR(PLAT_COLOR), .NPLAT(NPLAT), .PLAT_H(PLAT_H),
                  .PLAT_X0(PLAT_X0), .PLAT_X1(PLAT_X1), .PLAT_Y(PLAT_Y)) SCN (px, py, scene_px);

    assign VGA_color = erase == 0 ? px_color : scene_px;

    wire signed [9:0] spx = {2'b00, px};
    wire signed [9:0] spy = {3'b000, py};
    wire signed [9:0] sax = {2'b00, avoid_x};
    wire signed [9:0] say = {3'b000, avoid_y};
    wire in_player = (spx >= sax - 5) && (spx <= sax + 5) &&
                     (spy >= say - 6) && (spy <= say + 6);

    assign VGA_write = write & ~in_player;

    UpDn_count U2 (X0, clock, resetn, Ex, Lx, 1'b1, X);
        defparam U2.n = nX;

    UpDn_count U1 (Y0, clock, resetn, 1'b0, Ly, 1'b0, Y);
        defparam U1.n = nY;

    UpDn_count U3 ({nX{1'b0}}, clock, resetn, Exc, Lxc, 1'b1, XC);
        defparam U3.n = nX;

    UpDn_count U4 ({nY{1'b0}}, clock, resetn, Eyc, Lyc, 1'b1, YC);
        defparam U4.n = nY;

    Up_count U6 (clock, resetn, slow);
        defparam U6.n = KK;
    assign sync = (slow == {KK{1'b1}});

    always @ (*)
        case (y_Q)
            A:  if (start) Y_D = N; else Y_D = A;

            N:  if (!gnt) Y_D = N;
                else Y_D = B;

            B:  if (XC != XDIM-1) Y_D = B;
                else Y_D = C;
            C:  if (YC != YDIM-1) Y_D = B;
                else Y_D = D;

            D:  if (!sync) Y_D = D;
                else Y_D = E;
            E:  if (!gnt) Y_D = E;
                else Y_D = F;

            F:  if (XC != XDIM-1) Y_D = F;
                else Y_D = G;
            G:  if (YC != YDIM-1) Y_D = F;
                else Y_D = H;

            H:  if (X >= XSCREEN - XDIM) Y_D = M;
            else Y_D = I;
            I:  Y_D = J;

            J:  if (XC != XDIM-1) Y_D = J;
                else Y_D = K;
            K:  if (YC != YDIM-1) Y_D = J;
                else Y_D = L;
            L:  Y_D = D;

            M: Y_D = A;

            default: Y_D = A;
        endcase

    always @ (*)
    begin
        Lx = 1'b0; Ly = 1'b0; Lxc = 1'b0; Lyc = 1'b0; Exc = 1'b0; Eyc = 1'b0; done = 1'b0;
        erase = 1'b0; write = 1'b0; Ex = 1'b0; req = 1'b0;
        case (y_Q)
            A:  begin Lx = start; Ly = start; Lxc = 1'b1; Lyc = 1'b1; end

            N:  req = 1'b1;

            B:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            C:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            D:  Lyc = 1'b1;
            E:  req = 1'b1;

            F:  begin req = 1'b1; Exc = 1'b1; erase = 1'b1; write = 1'b1; end
            G:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            H:  begin req = 1'b1; Lyc = 1'b1; end

            I:  begin req = 1'b1; Ex = 1'b1; end

            J:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            K:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end
            L:  Lyc = 1'b1;

            M: begin done = 1'b1; end
        endcase
    end

    always @(posedge clock)
        if (resetn == 0)
            y_Q <= A;
        else
            y_Q <= Y_D;

endmodule

module player_object (Resetn, Clock, key_right, key_left, yell_pressed, jump_pressed, gnt, req,
                      VGA_x, VGA_y, VGA_color, VGA_write, obj_x, obj_y,
                      dp_x0, dp_x1, dp_y, ground_y);
    parameter XOFFSET = 80;
    parameter YOFFSET = 105;
    parameter BOX_SIZE_X = 11;
    parameter BOX_SIZE_Y = 13;
    parameter XSCREEN = 160;
    parameter YSCREEN = 120;
    parameter KK = 20;
    parameter BG_COLOR = 3'b000;

    parameter GROUND_Y     = 112;
    parameter GROUND_COLOR = 3'b110;
    parameter PLAT_COLOR   = 3'b011;

    parameter NPLAT  = 5;
    parameter PLAT_H = 3;
    parameter [NPLAT*8-1:0] PLAT_X0 = 0;
    parameter [NPLAT*8-1:0] PLAT_X1 = 0;
    parameter [NPLAT*8-1:0] PLAT_Y  = 0;

    parameter NDP = 6;

    input wire [NDP*8-1:0] dp_x0, dp_x1;
    input wire [NDP*7-1:0] dp_y;
    input wire [6:0]       ground_y;

    parameter JUMP_V   = 8; // upward speed given by a jump (pixels per tick)
    parameter GRAVITY  = 1; // speed change per tick (pixels per tick^2)
    parameter MAX_FALL = 2;
    localparam HALF_X  = BOX_SIZE_X >> 1;
    localparam HALF_Y  = BOX_SIZE_Y >> 1; // feet row = centre row + HALF of Y
    localparam CEIL_Y  = HALF_Y;

    parameter A = 3'b000, B = 3'b001, C = 3'b010, D = 3'b011, E = 3'b100,
              F = 3'b101, G = 3'b110, H = 3'b111, I = 4'd8;

    input wire Resetn, Clock;
    input wire key_right; // KEY[1] or right arrow or d
    input wire key_left; // KEY[3] or left arrow or a
    input wire yell_pressed; // SW[3] or mic input
    input wire jump_pressed; // KEY[2] or up arrow or w or space

    input wire gnt;
    output wire req;

    output wire [7:0] VGA_x;
    output wire [6:0] VGA_y;
    output wire [2:0] VGA_color;
    output wire VGA_write;

	 // give access to x and y so bird/platform doesn't overwrite
    output wire [7:0] obj_x;
    output wire [6:0] obj_y;

    wire [7:0] X, X0;
    reg  [6:0] Y;
    wire [3:0] XC;
    wire [3:0] YC;
    reg write, Lxc, Lyc, Exc, Eyc;
    reg erase;
    reg Lx, Ex;
    reg [3:0] y_Q, Y_D;

    reg [2:0] obj_color;

    assign X0 = XOFFSET;

	 // right = 1, left = 0
    wire move_dir = key_right;

	 // clamp at the left/right screen edge
    wire can_right = (X + HALF_X + 1 < XSCREEN);
    wire can_left  = (X > HALF_X);
    wire move_ok = (key_right && can_right) || (key_left && !key_right && can_left);


    reg signed [4:0] vy; // vertical speed in pixels per tick

    reg jump_req;
    always @(posedge Clock)
        if (!Resetn)
            jump_req <= 1'b0;
        else if (y_Q == E)
            jump_req <= 1'b0;
        else if (jump_pressed)
            jump_req <= 1'b1; // only update if pressed and cur state != E

	// platform collision checked every tick
    wire [NPLAT*8-1:0] pX0 = PLAT_X0;
    wire [NPLAT*8-1:0] pX1 = PLAT_X1;
    wire [NPLAT*8-1:0] pY  = PLAT_Y;

    reg supported;
    reg signed [4:0] vy_n;
    reg signed [8:0] y_try;
    reg        [6:0] Y_n;

    integer i;
    integer bnow, btry, ptop, qx0, qx1, land_row;
    reg landed, ovl, near_top;

    always @(*) begin
        bnow = Y + HALF_Y;

        supported = 1'b0;
        for (i = 0; i < NDP; i = i + 1) begin
            ptop = dp_y[i*7 +: 7];
            qx0  = dp_x0[i*8 +: 8];
            qx1  = dp_x1[i*8 +: 8];
            if ((X + HALF_X >= qx0) && (X <= qx1 + HALF_X) &&
                (bnow == ptop - 1 || bnow == ptop - 2))
                supported = 1'b1;
        end

		  // velocity (jump only if not already rising)
        if (supported && jump_req && vy >= 0)  vy_n = -JUMP_V;
        else if (supported && vy >= 0)         vy_n = 0;
        else if (vy + GRAVITY > MAX_FALL)      vy_n = MAX_FALL;
        else                                   vy_n = vy + GRAVITY;

        y_try = $signed({2'b00, Y}) + vy_n;
        Y_n   = y_try[6:0];
        btry  = y_try + HALF_Y;

        landed = 1'b0; land_row = 0;
        for (i = 0; i < NDP; i = i + 1) begin
            ptop = dp_y[i*7 +: 7];
            qx0  = dp_x0[i*8 +: 8];
            qx1  = dp_x1[i*8 +: 8];
            ovl  = (X + HALF_X >= qx0) && (X <= qx1 + HALF_X);
            if (ovl && vy_n >= 0 && bnow <= ptop - 1 && btry >= ptop - 2) begin
                if (!landed || (ptop - 1 - HALF_Y) < land_row)
                    land_row = ptop - 1 - HALF_Y;
                landed = 1'b1;
            end
        end

        if (landed) begin
            Y_n  = land_row[6:0];
            vy_n = 0;
        end
        else if (y_try < CEIL_Y) begin
            Y_n  = CEIL_Y;
            vy_n = 0;
        end
    end

	 // apply the physics once per redraw, as X moves in state E
    always @(posedge Clock)
        if (!Resetn) begin
            Y  <= YOFFSET;
            vy <= 0;
        end
        else if (y_Q == E) begin
            Y  <= Y_n;
            vy <= vy_n;
        end

    wire airborne   = !supported || (vy != 0);
    wire jump_start = jump_req && supported;

	 // redraw when: init, horizontal move, yell change, jump, or in the air
    reg first;
    reg yell_drawn;
    wire yell_changed = (yell_pressed != yell_drawn);
    wire moved_y = (Y_n != Y);
    wire redraw = first | move_ok | yell_changed | airborne | jump_start | moved_y;

    UpDn_count UX (X0, Clock, Resetn, Ex, Lx, move_dir, X);
        defparam UX.n = 8;

    UpDn_count U3 (4'd0, Clock, Resetn, Exc, Lxc, 1'b1, XC);
        defparam U3.n = 4;
    UpDn_count U4 (4'd0, Clock, Resetn, Eyc, Lyc, 1'b1, YC);
        defparam U4.n = 4;

    wire [KK-1:0] slow;
    Up_count U_slow (Clock, Resetn, slow);
        defparam U_slow.n = KK;
    wire speed_sync = (slow == {KK{1'b1}});

    always @ (*)
        case (y_Q)
            A:  Y_D = B;
            B:  if (redraw && speed_sync) Y_D = I;
                else Y_D = B;

            C:  if (XC != BOX_SIZE_X-1) Y_D = C;
                else Y_D = D;
            D:  if (YC != BOX_SIZE_Y-1) Y_D = C;
                else Y_D = E;

            E:  Y_D = F;

            F:  if (XC != BOX_SIZE_X-1) Y_D = F;
                else Y_D = G;
            G:  if (YC != BOX_SIZE_Y-1) Y_D = F;
                else Y_D = H;

            H:  Y_D = B;
            I:  if (gnt) Y_D = C;
                else Y_D = I;

            default: Y_D = A;
        endcase

    always @ (*)
    begin
        Lx = 1'b0; Ex = 1'b0; write = 1'b0;
        Lxc = 1'b0; Lyc = 1'b0; Exc = 1'b0; Eyc = 1'b0; erase = 1'b0;
        case (y_Q)
            A:  begin Lx = 1'b1; end
            B:  begin Lxc = 1'b1; Lyc = 1'b1; end
            C:  begin Exc = 1'b1; write = 1'b1; erase = 1'b1; end
            D:  begin Lxc = 1'b1; Eyc = 1'b1; erase = 1'b1; end
            E:  begin Ex = move_ok; Lxc = 1'b1; Lyc = 1'b1; end
            F:  begin Exc = 1'b1; write = 1'b1; end
            G:  begin Lxc = 1'b1; Eyc = 1'b1; end
            H:  ;
            I:  ;
        endcase
    end

    assign req = (y_Q >= C) && (y_Q <= I);

    always @(posedge Clock)
        if (!Resetn)
            y_Q <= 4'b0;
        else
            y_Q <= Y_D;

    always @(posedge Clock)
        if (!Resetn) begin
            first <= 1'b1;
            yell_drawn <= 1'b0;
        end
        else if (y_Q == E) begin
            first <= 1'b0;
            yell_drawn <= yell_pressed;
        end

	// character sprite
    wire glasses = (YC == 0) || (YC == 4) ||
                   (YC <= 4 && (XC == 0 || XC == 5 || XC == 10));
    wire eyes = (YC == 2) && (XC == 3 || XC == 7);

    always @(*) begin
        obj_color = 3'b010;

        if (yell_drawn) begin
            if (glasses)
                obj_color = 3'b000;
            else if (eyes)
                obj_color = 3'b000;
            else if (YC == 5 && XC >= 4 && XC <= 6)
                obj_color = 3'b111;
            else if (YC == 5 && XC == 7)
                obj_color = 3'b100;
            else if (YC >= 5 && YC <= 7 && XC >= 3 && XC <= 7)
                obj_color = 3'b100;
            else if (YC == 8 && XC >= 3 && XC <= 7)
                obj_color = 3'b000;
            else if (XC == 2 && YC >= 5 && YC <= 7)
                obj_color = 3'b000;
            else if (XC == 8 && YC >= 5 && YC <= 7)
                obj_color = 3'b000;
        end
        else begin
            if (glasses)
                obj_color = 3'b000;
            else if (eyes)
                obj_color = 3'b000;
            else if (YC == 6 && XC >= 2 && XC <= 8)
                obj_color = 3'b000;
        end
    end

	 // current screen coords
    wire [7:0] px = X - HALF_X + XC;
    wire [6:0] py = Y - HALF_Y + YC;

    wire [2:0] scene_px = (py >= ground_y) ? GROUND_COLOR : BG_COLOR;


    regn U7 (X - (BOX_SIZE_X >> 1) + XC, Resetn, 1'b1, Clock, VGA_x);
        defparam U7.n = 8;
    regn U8 (Y - (BOX_SIZE_Y >> 1) + YC, Resetn, 1'b1, Clock, VGA_y);
        defparam U8.n = 7;

    regn U9 (write, Resetn, 1'b1, Clock, VGA_write);
        defparam U9.n = 1;

    wire [2:0] color_next = erase ? scene_px : obj_color;
    regn U10 (color_next, Resetn, 1'b1, Clock, VGA_color);
        defparam U10.n = 3;

    assign obj_x = X;
    assign obj_y = Y;

endmodule

module regn(R, Resetn, E, Clock, Q);
    parameter n = 8;
    input wire [n-1:0] R;
    input wire Resetn, E, Clock;
    output reg [n-1:0] Q;

    always @(posedge Clock)
        if (!Resetn)
            Q <= 0;
        else if (E)
            Q <= R;
endmodule

// PS2 scan codes:
//     release:  F0 
//     extended:  E0 
module ps2_keys (clock, reset, received_data, received_data_en, left, right, jump);

    parameter [7:0] CODE_A     = 8'h1C;
    parameter [7:0] CODE_D     = 8'h23;
    parameter [7:0] CODE_W     = 8'h1D;
    parameter [7:0] CODE_SPACE = 8'h29;
	 // extended keys (E0, then)
    parameter [7:0] CODE_LEFT_ARROW  = 8'h6B;
    parameter [7:0] CODE_RIGHT_ARROW = 8'h74;
    parameter [7:0] CODE_UP_ARROW    = 8'h75;

    input  wire clock;
    input  wire reset; // active HIGH
    input  wire [7:0] received_data;
    input  wire received_data_en;
    output wire left, right, jump;

    reg got_break; // next code is a key release
    reg got_ext; // next code is extended key

    reg a_dn, d_dn, w_dn, space_dn;
    reg larrow_dn, rarrow_dn, uarrow_dn;

    always @(posedge clock) begin
        if (reset) begin
            got_break <= 1'b0;
            got_ext   <= 1'b0;
            a_dn <= 1'b0; d_dn <= 1'b0; w_dn <= 1'b0; space_dn <= 1'b0;
            larrow_dn <= 1'b0; rarrow_dn <= 1'b0; uarrow_dn <= 1'b0;
        end
        else if (received_data_en) begin
            case (received_data)
                8'hF0: got_break <= 1'b1;
                8'hE0: got_ext   <= 1'b1;
                default: begin
                    if (!got_ext) begin
                        if (received_data == CODE_A)     a_dn     <= !got_break;
                        if (received_data == CODE_D)     d_dn     <= !got_break;
                        if (received_data == CODE_W)     w_dn     <= !got_break;
                        if (received_data == CODE_SPACE) space_dn <= !got_break;
                    end
                    else begin
                        if (received_data == CODE_LEFT_ARROW)  larrow_dn <= !got_break;
                        if (received_data == CODE_RIGHT_ARROW) rarrow_dn <= !got_break;
                        if (received_data == CODE_UP_ARROW)    uarrow_dn <= !got_break;
                    end
                    got_break <= 1'b0;
                    got_ext   <= 1'b0;
                end
            endcase
        end
    end

    assign left  = a_dn | larrow_dn;
    assign right = d_dn | rarrow_dn;
    assign jump  = w_dn | space_dn | uarrow_dn;

endmodule

// one-clock start pulse every 2^N clocks; skipped while busy
module spawn_timer (clock, resetn, busy, start);
    parameter N = 29;
    parameter [N-1:0] INIT = 0;
    input wire clock, resetn, busy;
    output wire start;

    reg [N-1:0] count;
    always @(posedge clock)
        if (!resetn)
            count <= INIT;
        else
            count <= count + 1'b1;

    assign start = (count == {N{1'b1}}) & ~busy;
endmodule

module ground_fall (resetn, clock, gnt, req, VGA_x, VGA_y, VGA_color, VGA_write, done, obj_y, avoid_x, avoid_y);
    parameter nX = 8;
    parameter nY = 7;
    parameter XSCREEN = 160;
    parameter YSCREEN = 120;
    parameter [6:0] Y_START = 7'd112;
    parameter KK = 21;
    parameter [2:0] sky_color = 3'b001;

    parameter S_INIT       = 3'd0,
              S_WAIT       = 3'd1,
              S_REQ        = 3'd2,
              S_ERASE      = 3'd3,
              S_ERASE_NEXT = 3'd4,
              S_MOVE       = 3'd5,
              S_CHECK      = 3'd6,
              S_DONE       = 3'd7;

    input wire resetn, clock, gnt;
    output reg req;
    output wire [7:0] VGA_x;
    output wire [6:0] VGA_y;
    output wire [2:0] VGA_color;
    output wire VGA_write;
    output wire done;
    output wire [6:0] obj_y;
    input wire [7:0] avoid_x;
    input wire [6:0] avoid_y;

    wire [7:0] XC;
    wire [6:0] Y;
    wire [KK-1:0] slow;
    wire sync;

    reg Ey, Ly, Exc, Lxc;
    reg write;
    reg [2:0] y_Q, Y_D;

    assign obj_y = Y;
    assign done  = (y_Q == S_DONE);

    assign VGA_x     = XC;
    assign VGA_y     = Y;
    assign VGA_color = sky_color;

    wire in_player = (XC + 5 >= avoid_x) && (XC <= avoid_x + 5) &&
                     (Y + 6 >= avoid_y) && (Y <= avoid_y + 6);

    assign VGA_write = write & ~in_player;

    UpDn_count U1 (Y_START, clock, resetn, Ey, Ly, 1'b1, Y);
        defparam U1.n = nY;
    UpDn_count U3 ({nX{1'b0}}, clock, resetn, Exc, Lxc, 1'b1, XC);
        defparam U3.n = nX;

    Up_count U6 (clock, resetn, slow);
        defparam U6.n = KK;
    assign sync = (slow == {KK{1'b1}});

    always @(*)
        case (y_Q)
            S_INIT:       Y_D = S_WAIT;
            S_WAIT:       Y_D = sync ? S_REQ : S_WAIT;
            S_REQ:        Y_D = gnt ? S_ERASE : S_REQ;
            S_ERASE:      Y_D = (XC != XSCREEN-1) ? S_ERASE : S_ERASE_NEXT;
            S_ERASE_NEXT: Y_D = S_MOVE;
            S_MOVE:       Y_D = S_CHECK;
            S_CHECK:      Y_D = (Y >= YSCREEN) ? S_DONE : S_WAIT;
            S_DONE:       Y_D = S_DONE;
            default:      Y_D = S_INIT;
        endcase

    always @(*) begin
        Ey = 1'b0; Ly = 1'b0; Exc = 1'b0; Lxc = 1'b0;
        write = 1'b0; req = 1'b0;
        case (y_Q)
            S_INIT:       begin Ly = 1'b1; Lxc = 1'b1; end
            S_REQ:        req = 1'b1;
            S_ERASE:      begin req = 1'b1; Exc = 1'b1; write = 1'b1; end
            S_ERASE_NEXT: begin req = 1'b1; Lxc = 1'b1; end
            S_MOVE:       begin req = 1'b1; Ey = 1'b1; end
            default: ;
        endcase
    end

    always @(posedge clock)
        if (!resetn) y_Q <= S_INIT;
        else         y_Q <= Y_D;
endmodule



module platform (resetn, clock, gnt, req, VGA_x, VGA_y, VGA_color, VGA_write, start, done, busy, x_in, y_in, obj_x, obj_y, avoid_x, avoid_y);

    parameter RESOLUTION = "160x120";
    parameter nX = 8;
    parameter nY = 7;
    parameter COLOR_DEPTH = 3;
    parameter XSCREEN = 160;
    parameter YSCREEN = 120;
    parameter XDIM = 20, YDIM = 4;
    parameter sky_color = 3'b001;
    parameter KK = 24;
    parameter Y_END = 116;

    parameter A = 4'b0000,
              B = 4'b0001,
              C = 4'b0010,
              D = 4'b0011,
              E = 4'b0100,
              F = 4'b0101,
              G = 4'b0110,
              H = 4'b0111,
              I = 4'b1000,
              J = 4'b1001,
              K = 4'b1010,
              L = 4'b1011,
              M = 4'b1100,
              N = 4'b1101;

    input wire gnt;
    output reg req;
    input wire start;
    input wire [nX-1:0] x_in;
    input wire [nY-1:0] y_in;
    output wire busy;
    output wire [nX-1:0] obj_x;
    output wire [nY-1:0] obj_y;
    output reg done;
    input wire resetn, clock;
    output wire [7:0] VGA_x;
    output wire [6:0] VGA_y;
    output wire [2:0] VGA_color;
    output wire VGA_write;

    input wire [7:0] avoid_x;
    input wire [6:0] avoid_y;

    wire [7:0] X, XC, X0;
    wire [6:0] Y, YC, Y0;
    wire [KK-1:0] slow;

    reg Lx, Ly, Ey, Lxc, Lyc, Exc, Eyc;
    wire sync;
    reg erase;
    reg [3:0] y_Q, Y_D;
    reg write;

    wire is_green = ( YC == 0 && XC >= 0 && XC <= 19 )
                    || ( YC == 1 && XC >= 2 && XC <= 17 )
                    || ( YC == 2 && (XC >= 5 && XC <= 14) )
                    || ( YC == 3 && XC >= 7 && XC <= 12 );
    wire px_solid = is_green;
    wire [2:0] px_color = 3'b010;

    assign X0 = x_in;
    assign Y0 = y_in;

    assign busy  = (y_Q != A);
    assign obj_x = X;
    assign obj_y = Y;

    wire [7:0] px = X + XC;
    wire [6:0] py = Y + YC;
    assign VGA_x = px;
    assign VGA_y = py;
    assign VGA_color = erase == 0 ? px_color : sky_color;

    wire signed [9:0] spx = {2'b00, px};
    wire signed [9:0] spy = {3'b000, py};
    wire signed [9:0] sax = {2'b00, avoid_x};
    wire signed [9:0] say = {3'b000, avoid_y};
    wire in_player = (spx >= sax - 5) && (spx <= sax + 5) &&
                     (spy >= say - 6) && (spy <= say + 6);

    assign VGA_write = write & ~in_player & (py < YSCREEN);

    UpDn_count U2 (X0, clock, resetn, 1'b0, Lx, 1'b0, X);
        defparam U2.n = nX;

    UpDn_count U1 (Y0, clock, resetn, Ey, Ly, 1'b1, Y);
        defparam U1.n = nY;

    UpDn_count U3 ({nX{1'b0}}, clock, resetn, Exc, Lxc, 1'b1, XC);
        defparam U3.n = nX;

    UpDn_count U4 ({nY{1'b0}}, clock, resetn, Eyc, Lyc, 1'b1, YC);
        defparam U4.n = nY;

    Up_count U6 (clock, resetn, slow);
        defparam U6.n = KK;
    assign sync = (slow == {KK{1'b1}});

    always @ (*)
        case (y_Q)
            A:  if (start) Y_D = N; else Y_D = A;

            N:  if (!gnt) Y_D = N;
                else Y_D = B;

            B:  if (XC != XDIM-1) Y_D = B;
                else Y_D = C;
            C:  if (YC != YDIM-1) Y_D = B;
                else Y_D = D;

            D:  if (!sync) Y_D = D;
                else Y_D = E;
            E:  if (!gnt) Y_D = E;
                else Y_D = F;

            F:  if (XC != XDIM-1) Y_D = F;
                else Y_D = G;
            G:  if (YC != YDIM-1) Y_D = F;
                else Y_D = H;

            H:  if (Y >= Y_END) Y_D = M;
            else Y_D = I;
            I:  Y_D = J;

            J:  if (XC != XDIM-1) Y_D = J;
                else Y_D = K;
            K:  if (YC != YDIM-1) Y_D = J;
                else Y_D = L;
            L:  Y_D = D;

            M: Y_D = A;

            default: Y_D = A;
        endcase

    always @ (*)
    begin
        Lx = 1'b0; Ly = 1'b0; Lxc = 1'b0; Lyc = 1'b0; Exc = 1'b0; Eyc = 1'b0; done = 1'b0;
        erase = 1'b0; write = 1'b0; Ey = 1'b0; req = 1'b0;
        case (y_Q)
            A:  begin Lx = start; Ly = start; Lxc = 1'b1; Lyc = 1'b1; end

            N:  req = 1'b1;

            B:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            C:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            D:  Lyc = 1'b1;
            E:  req = 1'b1;

            F:  begin req = 1'b1; Exc = 1'b1; erase = 1'b1; write = 1'b1; end
            G:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            H:  begin req = 1'b1; Lyc = 1'b1; end

            I:  begin req = 1'b1; Ey = 1'b1; end

            J:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            K:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end
            L:  Lyc = 1'b1;

            M: begin done = 1'b1; end
        endcase
    end

    always @(posedge clock)
        if (resetn == 0)
            y_Q <= A;
        else
            y_Q <= Y_D;

endmodule

// turn audio samples into a single signal, level for writing to LEDS
module yell_detect (clock, resetn, sample_valid, sample, yell, level);

    parameter ATTACK_SHIFT = 2;
    parameter DECAY_SHIFT  = 11;
    parameter [15:0] THRESH_ON  = 16'd3000;
    parameter [15:0] THRESH_OFF = 16'd1500; 
    parameter [23:0] HOLD_CLKS  = 24'd7500000; // keep yell on at least 150 ms

    input  wire clock, resetn, sample_valid;
    input  wire signed [15:0] sample;
    output reg  yell;
    output wire [9:0] level;

    reg signed [23:0] dc;  // remove DC offset
    wire signed [15:0] centred = sample - $signed(dc[23:8]);

    always @(posedge clock)
        if (!resetn)
            dc <= 24'sd0;
        else if (sample_valid)
            dc <= dc + (($signed({sample, 8'b0}) - dc) >>> 10);

    wire [15:0] mag = centred[15] ? (~centred + 1'b1) : centred;

	 // follower for current loudness, aggregated over time
    reg [15:0] env;
    wire [15:0] decay_step = (env >> DECAY_SHIFT);

    always @(posedge clock)
        if (!resetn)
            env <= 16'd0;
        else if (sample_valid) begin
            if (mag > env)
                env <= env + ((mag - env) >> ATTACK_SHIFT);
            else if (env != 16'd0)
                env <= env - ((decay_step == 16'd0) ? 16'd1 : decay_step);
        end

	// hold, so yell doesn't flicker player sprite
    reg [23:0] hold;

    always @(posedge clock)
        if (!resetn) begin
            yell <= 1'b0;
            hold <= 24'd0;
        end
        else if (env > THRESH_ON) begin
            yell <= 1'b1;
            hold <= HOLD_CLKS;
        end
        else begin
            if (hold != 24'd0)
                hold <= hold - 1'b1;
            else if (env < THRESH_OFF)
                yell <= 1'b0;
        end

    assign level = { env > 16'd16384, env > 16'd8192, env > 16'd4096, env > 16'd2048,
                     env > 16'd1024,  env > 16'd512,  env > 16'd256,  env > 16'd128,
                     env > 16'd64,    env > 16'd32 };

endmodule

// WALL: 160x4 red bar (full screen width, no gap) falling from the top.
// kill is latched while the wall is active; the wall then finishes its erase and goes idle.
// dying is high while a kill is pending, so main can ignore the collision.
// erase paints the real background (ground / moving platforms / sky).
module wall (resetn, clock, gnt, req, VGA_x, VGA_y, VGA_color, VGA_write,
             start, done, busy, x_in, y_in, obj_x, obj_y,
             avoid_x, avoid_y, kill, dying,
             mp_ox, mp_oy, ground_y);

    parameter RESOLUTION = "160x120";
    parameter nX = 8;
    parameter nY = 7;
    parameter COLOR_DEPTH = 3;
    parameter XSCREEN = 160;
    parameter YSCREEN = 120;
    parameter XDIM = 160, YDIM = 4;
    parameter sky_color    = 3'b001;
    parameter GROUND_COLOR = 3'b110;
    parameter MPLAT_COLOR  = 3'b010;
    parameter WALL_COLOR   = 3'b100;
    parameter NPL = 5;
    parameter KK = 20;

    parameter A = 4'b0000,
              B = 4'b0001,
              C = 4'b0010,
              D = 4'b0011,
              E = 4'b0100,
              F = 4'b0101,
              G = 4'b0110,
              H = 4'b0111,
              I = 4'b1000,
              J = 4'b1001,
              K = 4'b1010,
              L = 4'b1011,
              M = 4'b1100,
              N = 4'b1101;

    input wire gnt;
    output reg req;
    input wire start;
    input wire [nX-1:0] x_in;
    input wire [nY-1:0] y_in;
    output wire busy;
    output wire [nX-1:0] obj_x;
    output wire [nY-1:0] obj_y;
    output reg done;
    input wire resetn, clock;
    output wire [7:0] VGA_x;
    output wire [6:0] VGA_y;
    output wire [2:0] VGA_color;
    output wire VGA_write;

    input wire [7:0] avoid_x;
    input wire [6:0] avoid_y;
    input wire kill;
    output wire dying;

    input wire [NPL*8-1:0] mp_ox;
    input wire [NPL*7-1:0] mp_oy;
    input wire [6:0] ground_y;

    wire [7:0] X, XC, X0;
    wire [6:0] Y, YC, Y0;
    wire [KK-1:0] slow;

    reg Lx, Ly, Ey, Lxc, Lyc, Exc, Eyc;
    wire sync;
    reg erase;
    reg [3:0] y_Q, Y_D;
    reg write;

    reg kill_q;
    always @(posedge clock)
        if (!resetn || y_Q == A)
            kill_q <= 1'b0;
        else if (kill)
            kill_q <= 1'b1;
    assign dying = kill_q;

    wire px_solid = 1'b1;
    wire [2:0] px_color = WALL_COLOR;

    assign X0 = x_in;
    assign Y0 = y_in;

    assign busy  = (y_Q != A);
    assign obj_x = X;
    assign obj_y = Y;

    wire [7:0] px = X + XC;
    wire [6:0] py = Y + YC;
    assign VGA_x = px;
    assign VGA_y = py;

    // background under (px, py): ground, else moving platform, else sky
    integer i, dx, dy;
    reg on_plat;
    always @(*) begin
        on_plat = 1'b0;
        for (i = 0; i < NPL; i = i + 1) begin
            dx = px - mp_ox[i*8 +: 8];
            dy = py - mp_oy[i*7 +: 7];
            if (dy >= 0 && dy <= 3 && dx >= 0 && dx <= 19) begin
                case (dy)
                    0: on_plat = 1'b1;
                    1: if (dx >= 2 && dx <= 17) on_plat = 1'b1;
                    2: if (dx >= 5 && dx <= 14) on_plat = 1'b1;
                    3: if (dx >= 7 && dx <= 12) on_plat = 1'b1;
                endcase
            end
        end
    end
    wire [2:0] bg_px = (py >= ground_y) ? GROUND_COLOR : (on_plat ? MPLAT_COLOR : sky_color);

    assign VGA_color = erase ? bg_px : px_color;

    wire signed [9:0] spx = {2'b00, px};
    wire signed [9:0] spy = {3'b000, py};
    wire signed [9:0] sax = {2'b00, avoid_x};
    wire signed [9:0] say = {3'b000, avoid_y};
    wire in_player = (spx >= sax - 5) && (spx <= sax + 5) &&
                     (spy >= say - 6) && (spy <= say + 6);

    assign VGA_write = write & ~in_player & (py < YSCREEN);

    UpDn_count U2 (X0, clock, resetn, 1'b0, Lx, 1'b0, X);
        defparam U2.n = nX;

    UpDn_count U1 (Y0, clock, resetn, Ey, Ly, 1'b1, Y);
        defparam U1.n = nY;

    UpDn_count U3 ({nX{1'b0}}, clock, resetn, Exc, Lxc, 1'b1, XC);
        defparam U3.n = nX;

    UpDn_count U4 ({nY{1'b0}}, clock, resetn, Eyc, Lyc, 1'b1, YC);
        defparam U4.n = nY;

    Up_count U6 (clock, resetn, slow);
        defparam U6.n = KK;
    assign sync = (slow == {KK{1'b1}});

    always @ (*)
        case (y_Q)
            A:  if (start) Y_D = N; else Y_D = A;

            N:  if (!gnt) Y_D = N;
                else Y_D = B;

            B:  if (XC != XDIM-1) Y_D = B;
                else Y_D = C;
            C:  if (YC != YDIM-1) Y_D = B;
                else Y_D = D;

            D:  if (!sync) Y_D = D;
                else Y_D = E;
            E:  if (!gnt) Y_D = E;
                else Y_D = F;

            F:  if (XC != XDIM-1) Y_D = F;
                else Y_D = G;
            G:  if (YC != YDIM-1) Y_D = F;
                else Y_D = H;

            H:  if (Y >= YSCREEN - YDIM || kill_q) Y_D = M;
                else Y_D = I;
            I:  Y_D = J;

            J:  if (XC != XDIM-1) Y_D = J;
                else Y_D = K;
            K:  if (YC != YDIM-1) Y_D = J;
                else Y_D = L;
            L:  Y_D = D;

            M: Y_D = A;

            default: Y_D = A;
        endcase

    always @ (*)
    begin
        Lx = 1'b0; Ly = 1'b0; Lxc = 1'b0; Lyc = 1'b0; Exc = 1'b0; Eyc = 1'b0; done = 1'b0;
        erase = 1'b0; write = 1'b0; Ey = 1'b0; req = 1'b0;
        case (y_Q)
            A:  begin Lx = start; Ly = start; Lxc = 1'b1; Lyc = 1'b1; end

            N:  req = 1'b1;

            B:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            C:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            D:  Lyc = 1'b1;
            E:  req = 1'b1;

            F:  begin req = 1'b1; Exc = 1'b1; erase = 1'b1; write = 1'b1; end
            G:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end

            H:  begin req = 1'b1; Lyc = 1'b1; end

            I:  begin req = 1'b1; Ey = 1'b1; end

            J:  begin req = 1'b1; Exc = 1'b1; write = px_solid; end
            K:  begin req = 1'b1; Lxc = 1'b1; Eyc = 1'b1; end
            L:  Lyc = 1'b1;

            M: begin done = 1'b1; end
        endcase
    end

    always @(posedge clock)
        if (resetn == 0)
            y_Q <= A;
        else
            y_Q <= Y_D;

endmodule

module plat_loop (resetn, clock, gnt, req, VGA_x, VGA_y, VGA_color, VGA_write, avoid_x, avoid_y, plat_x, plat_y, prev_x, rnd);
    parameter [7:0] X_POS  = 8'd70;      // X for the very first fall only
    parameter [6:0] Y_INIT = 7'd0;
    parameter KK = 21;
    parameter [2:0] sky_color = 3'b001;
    parameter Y_END = 120;
    parameter [7:0] MAX_X = 8'd140;      // rightmost left edge (platform is 20 wide)

    input wire resetn, clock, gnt;
    output wire req;
    output wire [7:0] VGA_x;
    output wire [6:0] VGA_y;
    output wire [2:0] VGA_color;
    output wire VGA_write;
    input wire [7:0] avoid_x;
    input wire [6:0] avoid_y;
    output wire [7:0] plat_x;
    output wire [6:0] plat_y;
    input wire [7:0] prev_x;             // left edge of the platform just below this one's spawn
    input wire [5:0] rnd;

    wire done, busy;
    wire [7:0] obj_x;
    wire [6:0] obj_y;

    reg first;   // 1 until the first fall has finished
    always @(posedge clock)
        if (!resetn)
            first <= 1'b1;
        else if (done)
            first <= 1'b0;

    // next X = prev_x +/- step, step = 8..31 px
    wire [4:0] r5   = rnd[4:0];
    wire [7:0] step = (r5 < 5'd20) ? ({3'b000, r5} + 8'd20) : {3'b000, r5};
    wire [8:0] sum  = {1'b0, prev_x} + {1'b0, step};
    wire [7:0] diff = prev_x - step;
    wire can_add    = (sum <= {1'b0, MAX_X});
    wire can_sub    = (prev_x >= step);
    // rnd[5] picks the direction; if that side is off screen, go the other way
    wire [7:0] new_x = rnd[5] ? (can_add ? sum[7:0] : diff)
                              : (can_sub ? diff      : sum[7:0]);

    platform #(.KK(KK), .sky_color(sky_color), .Y_END(Y_END)) P (
        resetn, clock, gnt, req, VGA_x, VGA_y, VGA_color, VGA_write,
        1'b1, done, busy, (first ? X_POS : new_x), (first ? Y_INIT : 7'd0),
        obj_x, obj_y, avoid_x, avoid_y);

    assign plat_x = obj_x;
    assign plat_y = obj_y;

endmodule

module hex7seg (digit, seg);
    input  wire [3:0] digit;
    output reg  [6:0] seg;

    always @(*)
        case (digit)
            4'd0: seg = 7'b1000000;
            4'd1: seg = 7'b1111001;
            4'd2: seg = 7'b0100100;
            4'd3: seg = 7'b0110000;
            4'd4: seg = 7'b0011001;
            4'd5: seg = 7'b0010010;
            4'd6: seg = 7'b0000010;
            4'd7: seg = 7'b1111000;
            4'd8: seg = 7'b0000000;
            4'd9: seg = 7'b0010000;
            default: seg = 7'b1111111;   // blank
        endcase
endmodule
