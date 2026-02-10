// Algorithmic Wind Chimes on iCEstick
//
// Five voices play random notes from a C major pentatonic scale,
// each at a different tempo and octave. The result is a never-ending
// ambient soundscape like wind chimes or a music box. Sine wavetable
// synthesis over I2S to Pmod I2S2 with Haas stereo effect.
//
// Voice 0 (bass):    octave 3, ~1.4s between notes
// Voice 1 (pad):     octave 4, ~0.7s
// Voice 2 (melody):  octave 5, ~0.35s
// Voice 3 (arpeggio): octave 5, ~0.17s
// Voice 4 (sparkle): octave 6, ~0.087s

module musicbox (
    input  wire clk,        // 12 MHz
    output wire [4:0] led,  // 5 LEDs — pulse with note envelopes
    output wire i2s_mclk,
    output wire i2s_lrclk,
    output wire i2s_sclk,
    output reg  i2s_din,
    output wire uart_tx     // tied idle (unused)
);

    assign uart_tx = 1'b1;

    // ── Counters ─────────────────────────────────────────────────
    reg  [7:0]  pwm;
    reg  [24:0] timer;
    reg  [15:0] lfsr;
    wire fb = lfsr[15] ^ lfsr[14] ^ lfsr[12] ^ lfsr[3];

    // ── Note Triggers (polyrhythmic, from timer bit edges) ───────
    reg [4:0] prev_trig;
    wire [4:0] step_edge;
    assign step_edge[0] = timer[23] & ~prev_trig[0];
    assign step_edge[1] = timer[22] & ~prev_trig[1];
    assign step_edge[2] = timer[21] & ~prev_trig[2];
    assign step_edge[3] = timer[20] & ~prev_trig[3];
    assign step_edge[4] = timer[19] & ~prev_trig[4];

    // ── Voice State ──────────────────────────────────────────────
    reg [15:0] tone [0:4];   // 16-bit tone phase accumulators
    reg [15:0] atw  [0:4];   // Audio tuning words (loaded from scale BRAM)
    reg  [7:0] env  [0:4];   // Envelope amplitude (255=max, decays to 0)

    // ── Scale BRAM ── C major pentatonic across 4 octaves ────────
    // Address = {octave[1:0], note[2:0]}, notes 0-4 valid, 5-7 = rest (ATW=0)
    // C  D  E  G  A  in each octave
    reg  [4:0] scale_addr;
    wire [15:0] scale_out;

    SB_RAM40_4K #(
        .WRITE_MODE(0), .READ_MODE(0),
        .INIT_0(256'h00000000000002670224_01CD019B016E0000000000000134011200E600CD00B7),
        .INIT_1(256'h0000000000000_99E0891073306_6B05B700000000000004CF044803_9A033502DB)
    ) scale_table (
        .RDATA(scale_out),
        .RADDR({6'b0, scale_addr}),
        .RCLK(clk), .RCLKE(1'b1), .RE(1'b1),
        .WDATA(16'b0), .WADDR(11'b0),
        .WCLK(clk), .WCLKE(1'b0), .WE(1'b0)
    );

    // ── Sine Wavetable (256×16, same as fireflies) ───────────────
    reg  [7:0] wave_addr;
    wire [15:0] wave_out;

    SB_RAM40_4K #(
        .WRITE_MODE(0), .READ_MODE(0),
        .INIT_0(256'h002E002B002800250022001F001C0019001600130010000C0009000600030000),
        .INIT_1(256'h0058005500530051004E004C0049004700440041003F003C0039003600330031),
        .INIT_2(256'h0074007300710070006F006D006B006A00680066006400620060005E005C005A),
        .INIT_3(256'h007F007F007F007E007E007E007D007D007C007B007A007A0079007800760075),
        .INIT_4(256'h007600780079007A007A007B007C007D007D007E007E007E007F007F007F007F),
        .INIT_5(256'h005C005E00600062006400660068006A006B006D006F00700071007300740075),
        .INIT_6(256'h003300360039003C003F0041004400470049004C004E0051005300550058005A),
        .INIT_7(256'h000300060009000C0010001300160019001C001F002200250028002B002E0031),
        .INIT_8(256'hFFD2FFD5FFD8FFDBFFDEFFE1FFE4FFE7FFEAFFEDFFF0FFF4FFF7FFFAFFFD0000),
        .INIT_9(256'hFFA8FFABFFADFFAFFFB2FFB4FFB7FFB9FFBCFFBFFFC1FFC4FFC7FFCAFFCDFFCF),
        .INIT_A(256'hFF8CFF8DFF8FFF90FF91FF93FF95FF96FF98FF9AFF9CFF9EFFA0FFA2FFA4FFA6),
        .INIT_B(256'hFF81FF81FF81FF82FF82FF82FF83FF83FF84FF85FF86FF86FF87FF88FF8AFF8B),
        .INIT_C(256'hFF8AFF88FF87FF86FF86FF85FF84FF83FF83FF82FF82FF82FF81FF81FF81FF81),
        .INIT_D(256'hFFA4FFA2FFA0FF9EFF9CFF9AFF98FF96FF95FF93FF91FF90FF8FFF8DFF8CFF8B),
        .INIT_E(256'hFFCDFFCAFFC7FFC4FFC1FFBFFFBCFFB9FFB7FFB4FFB2FFAFFFADFFABFFA8FFA6),
        .INIT_F(256'hFFFDFFFAFFF7FFF4FFF0FFEDFFEAFFE7FFE4FFE1FFDEFFDBFFD8FFD5FFD2FFCF)
    ) wavetable (
        .RDATA(wave_out),
        .RADDR({3'b0, wave_addr}),
        .RCLK(clk), .RCLKE(1'b1), .RE(1'b1),
        .WDATA(16'b0), .WADDR(11'b0),
        .WCLK(clk), .WCLKE(1'b0), .WE(1'b0)
    );

    // ── I2S Clocks ───────────────────────────────────────────────
    assign i2s_mclk  = clk;
    assign i2s_sclk  = pwm[1];
    assign i2s_lrclk = pwm[7];

    // ── Audio: Serialized Channel Processing (1 voice/clk) ───────
    reg [15:0] ch_tone;
    reg [15:0] ch_atw;
    reg [7:0]  ch_env;
    always @(*) begin
        case (pwm[2:0])
            3'd1:    begin ch_tone = tone[0]; ch_atw = atw[0]; ch_env = env[0]; end
            3'd2:    begin ch_tone = tone[1]; ch_atw = atw[1]; ch_env = env[1]; end
            3'd3:    begin ch_tone = tone[2]; ch_atw = atw[2]; ch_env = env[2]; end
            3'd4:    begin ch_tone = tone[3]; ch_atw = atw[3]; ch_env = env[3]; end
            default: begin ch_tone = tone[4]; ch_atw = atw[4]; ch_env = env[4]; end
        endcase
    end

    wire [15:0] tone_nxt = ch_tone + ch_atw;

    // Shift-based volume scaling from envelope
    wire [2:0] vol_sel = ch_env[7:5];
    wire signed [15:0] product = (vol_sel == 3'd0) ? 16'sd0 :
                                  (vol_sel == 3'd1) ? $signed(wave_out) >>> 6 :
                                  (vol_sel == 3'd2) ? $signed(wave_out) >>> 5 :
                                  (vol_sel == 3'd3) ? $signed(wave_out) >>> 4 :
                                  (vol_sel == 3'd4) ? $signed(wave_out) >>> 3 :
                                  (vol_sel == 3'd5) ? $signed(wave_out) >>> 2 :
                                  (vol_sel == 3'd6) ? $signed(wave_out) >>> 1 :
                                                      $signed(wave_out);

    // ── Audio: Mix & Haas Stereo ─────────────────────────────────
    reg signed [15:0] mix_acc;
    reg  [5:0] haas_wr;
    wire [15:0] haas_rd;

    SB_RAM40_4K #(
        .WRITE_MODE(0), .READ_MODE(0)
    ) haas_ram (
        .RDATA(haas_rd),
        .RADDR({2'b0, haas_wr + 6'd17, 3'b0}),  // Fixed ~1ms Haas delay
        .RCLK(clk), .RCLKE(1'b1), .RE(1'b1),
        .WDATA(mix_acc),
        .WADDR({2'b0, haas_wr, 3'b0}),
        .WCLK(clk), .WCLKE(1'b1),
        .WE(pwm == 8'd7)
    );

    wire signed [15:0] audio_l = mix_acc;
    wire signed [15:0] audio_r = $signed(haas_rd);

    // ── I2S Shift Register ───────────────────────────────────────
    reg [15:0] i2s_shift;

    // ── LED: brightness from envelope ────────────────────────────
    assign led[0] = (env[0] > pwm);
    assign led[1] = (env[1] > pwm);
    assign led[2] = (env[2] > pwm);
    assign led[3] = (env[3] > pwm);
    assign led[4] = (env[4] > pwm);

    // ── ATW load pipeline ────────────────────────────────────────
    // step_edge fires → set scale_addr → 1 clock later → capture scale_out
    reg [4:0] atw_load;  // One-hot: which voice's ATW to load next clock

    // ── Power-On State ───────────────────────────────────────────
    initial begin
        pwm       = 0;
        timer     = 0;
        lfsr      = 16'hACE1;
        prev_trig = 0;
        tone[0] = 0; tone[1] = 0; tone[2] = 0; tone[3] = 0; tone[4] = 0;
        atw[0]  = 0; atw[1]  = 0; atw[2]  = 0; atw[3]  = 0; atw[4]  = 0;
        env[0]  = 0; env[1]  = 0; env[2]  = 0; env[3]  = 0; env[4]  = 0;
        wave_addr = 0;
        mix_acc   = 0;
        haas_wr   = 0;
        i2s_shift = 0;
        i2s_din   = 0;
        scale_addr = 0;
        atw_load  = 0;
    end

    // ── Clocked Logic ────────────────────────────────────────────
    always @(posedge clk) begin
        pwm   <= pwm   + 1'd1;
        timer <= timer + 1'd1;
        lfsr  <= {lfsr[14:0], fb};
        prev_trig <= {timer[19], timer[20], timer[21], timer[22], timer[23]};

        // ── Note Triggers ────────────────────────────────────────
        // When a voice triggers: reset tone phase, set envelope,
        // and schedule ATW load from scale BRAM (1-clock pipeline)
        atw_load <= 5'd0;  // Default: no ATW load pending

        if (step_edge[0]) begin
            tone[0] <= 16'd0;
            env[0]  <= (lfsr[2:0] < 3'd5) ? 8'd255 : 8'd0;
            scale_addr <= {2'd0, lfsr[2:0]};  // octave 3
            atw_load[0] <= 1'b1;
        end else if (step_edge[1]) begin
            tone[1] <= 16'd0;
            env[1]  <= (lfsr[2:0] < 3'd5) ? 8'd255 : 8'd0;
            scale_addr <= {2'd1, lfsr[2:0]};  // octave 4
            atw_load[1] <= 1'b1;
        end else if (step_edge[2]) begin
            tone[2] <= 16'd0;
            env[2]  <= (lfsr[2:0] < 3'd5) ? 8'd255 : 8'd0;
            scale_addr <= {2'd2, lfsr[2:0]};  // octave 5
            atw_load[2] <= 1'b1;
        end else if (step_edge[3]) begin
            tone[3] <= 16'd0;
            env[3]  <= (lfsr[2:0] < 3'd5) ? 8'd255 : 8'd0;
            scale_addr <= {2'd2, lfsr[2:0]};  // octave 5
            atw_load[3] <= 1'b1;
        end else if (step_edge[4]) begin
            tone[4] <= 16'd0;
            env[4]  <= (lfsr[2:0] < 3'd5) ? 8'd255 : 8'd0;
            scale_addr <= {2'd3, lfsr[2:0]};  // octave 6
            atw_load[4] <= 1'b1;
        end

        // Capture ATW from scale BRAM (1-clock read latency)
        if (atw_load[0]) atw[0] <= scale_out;
        if (atw_load[1]) atw[1] <= scale_out;
        if (atw_load[2]) atw[2] <= scale_out;
        if (atw_load[3]) atw[3] <= scale_out;
        if (atw_load[4]) atw[4] <= scale_out;

        // ── Wavetable address (one cycle ahead of audio processing) ──
        case (pwm[2:0])
            3'd0: wave_addr <= tone[0][15:8];
            3'd1: wave_addr <= tone[1][15:8];
            3'd2: wave_addr <= tone[2][15:8];
            3'd3: wave_addr <= tone[3][15:8];
            3'd4: wave_addr <= tone[4][15:8];
            default: ;
        endcase

        // ── Audio: tone advance + envelope decay + mix ───────────
        if (pwm[7:3] == 5'd0) begin
            case (pwm[2:0])
                3'd1: begin tone[0]<=tone_nxt; mix_acc<=product;
                    if (&timer[15:8] && env[0]>0) env[0]<=env[0]-1'd1; end
                3'd2: begin tone[1]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (&timer[14:8] && env[1]>0) env[1]<=env[1]-1'd1; end
                3'd3: begin tone[2]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (&timer[12:8] && env[2]>0) env[2]<=env[2]-1'd1; end
                3'd4: begin tone[3]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (&timer[11:8] && env[3]>0) env[3]<=env[3]-1'd1; end
                3'd5: begin tone[4]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (&timer[10:8] && env[4]>0) env[4]<=env[4]-1'd1; end
                default: ;
            endcase
        end

        // ── Haas delay pointer ───────────────────────────────────
        if (pwm == 8'd7)
            haas_wr <= haas_wr + 1'd1;

        // ── I2S: stereo output ───────────────────────────────────
        if (pwm[1:0] == 2'b00) begin
            if (pwm[6:2] == 5'd0) begin
                if (!pwm[7]) begin
                    i2s_din   <= audio_l[15];
                    i2s_shift <= {audio_l[14:0], 1'b0};
                end else begin
                    i2s_din   <= audio_r[15];
                    i2s_shift <= {audio_r[14:0], 1'b0};
                end
            end else if (pwm[6:2] <= 5'd15) begin
                i2s_din   <= i2s_shift[15];
                i2s_shift <= {i2s_shift[14:0], 1'b0};
            end else begin
                i2s_din <= 1'b0;
            end
        end
    end

endmodule
