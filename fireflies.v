// Firefly Synchronization on iCEstick
//
// Five hardware oscillators simulate fireflies that naturally synchronize
// through pulse-coupled interactions (Mirollo-Strogatz model). Each LED
// represents one firefly with smooth PWM brightness. Watch them blink
// independently at first, then gradually lock into unison. Every ~45s,
// an LFSR scrambles the phases so the sync process replays.
//
// Audio: each firefly produces a tone (A minor pentatonic) that pulses
// with its flash. Square waves are softened by a 1-pole IIR filter and
// output over I2S to a Pmod I2S2 DAC on the PMOD header.

module fireflies (
    input  wire clk,        // 12 MHz
    output wire [4:0] led,  // 5 LEDs (active high)
    // I2S DAC — directly drives Pmod I2S2 top row (active low accent)
    output wire i2s_mclk,   // PMOD pin 1 → MCLK  12 MHz
    output wire i2s_lrclk,  // PMOD pin 2 → LRCLK 46.875 kHz
    output wire i2s_sclk,   // PMOD pin 3 → SCLK  3 MHz
    output reg  i2s_din,    // PMOD pin 4 → SDIN
    // Serial telemetry — FTDI Channel B (directly to host via USB)
    output wire uart_tx     // 115200 8N1, ~11 packets/sec
);

    // ── Phase Accumulators (32-bit DDS) ──────────────────────────
    // Full cycle = 2^32 / (12e6 × TW) seconds
    reg [31:0] phase [0:4];

    // Tuning words → slightly different natural frequencies
    //   TW=235 → 1.523s    TW=243 → 1.473s    (~3.3% spread)
    localparam [31:0] TW0 = 32'd235;
    localparam [31:0] TW1 = 32'd237;
    localparam [31:0] TW2 = 32'd239;
    localparam [31:0] TW3 = 32'd241;
    localparam [31:0] TW4 = 32'd243;

    // ── Flash Detection ──────────────────────────────────────────
    // Flash zone = top 1/8 of phase (bits[31:29]==111, ~187 ms)
    // A bright pulse at entry, then smooth fade to dark.
    reg  [4:0] was_flash;
    wire [4:0] in_flash;
    wire [4:0] flash_rise;

    genvar g;
    generate for (g = 0; g < 5; g = g + 1) begin : det
        assign in_flash[g]   = (phase[g][31:29] == 3'b111);
        assign flash_rise[g] = in_flash[g] & ~was_flash[g];
    end endgenerate

    // ── Pulse Coupling ───────────────────────────────────────────
    // Phase-gated: only advance fireflies in the upper half of their
    // cycle (approaching the flash zone) and NOT already flashing.
    // This breaks the symmetry that would otherwise cause coupling
    // to cancel out over a full cycle. Variable coupling strength.
    wire [31:0] coup [0:4];
    generate for (g = 0; g < 5; g = g + 1) begin : cp
        wire vuln = phase[g][31] & ~in_flash[g]; // upper half, not flashing
        wire c0 = (g != 0) & flash_rise[0];
        wire c1 = (g != 1) & flash_rise[1];
        wire c2 = (g != 2) & flash_rise[2];
        wire c3 = (g != 3) & flash_rise[3];
        wire c4 = (g != 4) & flash_rise[4];
        wire [2:0] cnt = c0 + c1 + c2 + c3 + c4;
        // Variable coupling strength — 2 levels over ~45s cycle
        wire [31:0] coup_base = timer[28] ? {4'b0, cnt, 25'b0} :
                                            {2'b0, cnt, 27'b0};
        assign coup[g] = vuln ? coup_base : 32'd0;
    end endgenerate

    // ── Brightness & PWM (46.875 kHz) ────────────────────────────
    reg  [7:0] pwm;
    wire [7:0] bright [0:4];

    generate for (g = 0; g < 5; g = g + 1) begin : br
        // Simplified exponential flash profile
        wire [7:0] pos = phase[g][28:21];
        wire [7:0] bri_val = (pos[7:5] == 3'd0) ? 8'd255 :
                             (pos[7:5] == 3'd1) ? 8'd127 :
                             (pos[7:5] == 3'd2) ? 8'd63  :
                             (pos[7:5] == 3'd3) ? 8'd31  :
                             (pos[7:5] == 3'd4) ? 8'd15  :
                             (pos[7:5] == 3'd5) ? 8'd7   :
                             (pos[7:5] == 3'd6) ? 8'd3   : 8'd1;
        assign bright[g] = in_flash[g] ? bri_val : 8'd0;
        assign led[g] = (bright[g] > pwm);
    end endgenerate

    // ── I2S Clock Outputs ────────────────────────────────────────
    // MCLK = 12 MHz, SCLK = MCLK/4 = 3 MHz, LRCLK = MCLK/256 = 46.875 kHz
    assign i2s_mclk  = clk;
    assign i2s_sclk  = pwm[1];
    assign i2s_lrclk = pwm[7];

    // ── Audio: Tone Generators (16-bit DDS at 46.875 kHz) ────────
    // A minor pentatonic scale — natural, ambient, firefly-like
    reg [15:0] tone [0:4];
    
    // Default tuning (unsynchronized)
    localparam [15:0] ATW0 = 16'd615;   // A4 ≈ 440 Hz
    localparam [15:0] ATW1 = 16'd731;   // C5 ≈ 523 Hz
    localparam [15:0] ATW2 = 16'd821;   // D5 ≈ 587 Hz
    localparam [15:0] ATW3 = 16'd922;   // E5 ≈ 659 Hz
    localparam [15:0] ATW4 = 16'd1096;  // G5 ≈ 784 Hz
    
    // Synchronized chord voicing (Am chord with octave spread)
    localparam [15:0] ATW0_SYNC = 16'd308;   // A3 ≈ 220 Hz (bass)
    localparam [15:0] ATW1_SYNC = 16'd731;   // C5 ≈ 523 Hz (same)
    localparam [15:0] ATW2_SYNC = 16'd922;   // E5 ≈ 659 Hz (was D5)
    localparam [15:0] ATW3_SYNC = 16'd1096;  // G5 ≈ 784 Hz (was E5)
    localparam [15:0] ATW4_SYNC = 16'd1230;  // A6 ≈ 880 Hz (sparkle)

    // ── Audio: BRAM Sine Wavetable ──────────────────────────────
    // 256 samples of sine wave, signed 8-bit stored in 16-bit words
    // Using SB_RAM40_4K configured as 256x16
    reg [7:0] wave_addr;
    wire [15:0] wave_out;
    
    SB_RAM40_4K #(
        .WRITE_MODE(0),
        .READ_MODE(0),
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
        .RCLK(clk),
        .RCLKE(1'b1),
        .RE(1'b1),
        .WDATA(16'b0),
        .WADDR(11'b0),
        .WCLK(clk),
        .WCLKE(1'b0),
        .WE(1'b0)
    );

    // ── Audio: Sync Detection & State ────────────────────────────
    wire all_flash = &in_flash;
    reg synced;

    // ── Audio: Soft-Attack Envelope ───────────────────────────────
    // Ramps amplitude up over ~1.8 ms (85 samples) at flash onset
    // to prevent clicks. Decay follows brightness instantly.
    reg [7:0] env [0:4];

    // ── Audio: Serialized Channel Processing ─────────────────────
    // One channel per clock at pwm 1..5 — shares arithmetic across
    // all five voices instead of duplicating it five times.
    reg [15:0]        ch_tone;
    reg [7:0]         ch_bri;
    reg [7:0]         ch_env;
    reg [15:0]        ch_atw;
    always @(*) begin
        case (pwm[2:0])
            3'd1:    begin 
                ch_tone = tone[0]; ch_bri = bright[0]; ch_env = env[0]; 
                ch_atw = synced ? ATW0_SYNC : ATW0;
            end
            3'd2:    begin 
                ch_tone = tone[1]; ch_bri = bright[1]; ch_env = env[1]; 
                ch_atw = synced ? ATW1_SYNC : ATW1;
            end
            3'd3:    begin 
                ch_tone = tone[2]; ch_bri = bright[2]; ch_env = env[2]; 
                ch_atw = synced ? ATW2_SYNC : ATW2;
            end
            3'd4:    begin 
                ch_tone = tone[3]; ch_bri = bright[3]; ch_env = env[3]; 
                ch_atw = synced ? ATW3_SYNC : ATW3;
            end
            default: begin 
                ch_tone = tone[4]; ch_bri = bright[4]; ch_env = env[4]; 
                ch_atw = synced ? ATW4_SYNC : ATW4;
            end
        endcase
    end

    wire [15:0] tone_nxt = ch_tone + ch_atw;
    // Envelope: soft attack (~1.8ms), ~100ms decay tail via slower update
    wire [7:0] env_nxt = (ch_bri > ch_env) ?
        ((ch_bri - ch_env > 8'd3) ? (ch_env + 8'd3) : ch_bri) :
        ((ch_env > 8'd0) ? (ch_env - 8'd1) : 8'd0);
    
    // Wavetable audio with shift-based volume, -3dB per channel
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
    // Dynamic Haas: wide stereo when scattered, tight when synchronized
    // Unsync: 47 samples (~1ms), Synced: 3 samples (~64µs, near-mono)
    reg signed [15:0] mix_acc;
    reg [5:0] haas_wr;
    reg [5:0] haas_offset;
    wire [15:0] haas_rd;

    SB_RAM40_4K #(
        .WRITE_MODE(0),    // 256×16
        .READ_MODE(0)
    ) haas_ram (
        .RDATA(haas_rd),
        .RADDR({2'b0, haas_wr + haas_offset, 3'b0}),
        .RCLK(clk),
        .RCLKE(1'b1),
        .RE(1'b1),
        .WDATA(mix_acc),
        .WADDR({2'b0, haas_wr, 3'b0}),
        .WCLK(clk),
        .WCLKE(1'b1),
        .WE(pwm == 8'd7)   // write complete mix, 1 cycle after last channel
    );

    wire signed [15:0] audio_l = mix_acc;
    wire signed [15:0] audio_r = $signed(haas_rd);

    // ── I2S Shift Register ───────────────────────────────────────
    reg [15:0] i2s_shift;

    // ── UART TX (115200 8N1) ─────────────────────────────────────
    // 12 MHz / 104 ≈ 115384 baud (0.16% error)
    reg  [9:0] tx_sr;           // {stop, data[7:0], start}, shifts right
    reg  [3:0] tx_bits;         // bits remaining (0 = idle)
    reg  [6:0] tx_div;          // baud divider 0–103
    assign uart_tx = tx_sr[0];

    // ── Telemetry Packet Sender ──────────────────────────────────
    // Packet (16 bytes): 0x55 + 5×{phase[31:24], phase[23:16], bright}
    localparam [1:0] PKT_IDLE = 0, PKT_SYNC = 1, PKT_DATA = 2;
    reg [1:0] pkt_state;
    reg [2:0] pkt_fly;          // 0–4 firefly index
    reg [1:0] pkt_sub;          // 0–2 byte within group
    reg       pkt_arm;          // edge detect on timer[19] → ~11.4 Hz

    // Byte MUX: 5:1 firefly select, then 3:1 byte select
    reg [15:0] sel_phi;
    reg  [7:0] sel_bri;
    always @(*) begin
        case (pkt_fly)
            3'd0:    begin sel_phi = phase[0][31:16]; sel_bri = bright[0]; end
            3'd1:    begin sel_phi = phase[1][31:16]; sel_bri = bright[1]; end
            3'd2:    begin sel_phi = phase[2][31:16]; sel_bri = bright[2]; end
            3'd3:    begin sel_phi = phase[3][31:16]; sel_bri = bright[3]; end
            default: begin sel_phi = phase[4][31:16]; sel_bri = bright[4]; end
        endcase
    end
    reg [7:0] tx_byte;
    always @(*) begin
        case (pkt_sub)
            2'd0:    tx_byte = sel_phi[15:8];
            2'd1:    tx_byte = sel_phi[7:0];
            default: tx_byte = sel_bri;
        endcase
    end

    // ── Disruption Timer (~45 s) ─────────────────────────────────
    // Periodically scatter phases so the sync demo replays endlessly.
    reg [28:0] timer;
    wire disrupt = (timer == 29'd0);

    // ── LFSR (16-bit, maximal-length) ────────────────────────────
    // x^16 + x^15 + x^13 + x^4 + 1  (period 65535)
    reg [15:0] lfsr;
    wire fb = lfsr[15] ^ lfsr[14] ^ lfsr[12] ^ lfsr[3];

    // ── Power-On State ───────────────────────────────────────────
    initial begin
        phase[0] = 32'd0;
        phase[1] = 32'd858993459;    // 1/5 of cycle
        phase[2] = 32'd1717986918;   // 2/5
        phase[3] = 32'd2576980377;   // 3/5
        phase[4] = 32'd3435973836;   // 4/5
        was_flash = 5'd0;
        pwm       = 8'd0;
        timer     = 29'd1;
        lfsr      = 16'hACE1;
        tone[0] = 0; tone[1] = 0; tone[2] = 0; tone[3] = 0; tone[4] = 0;
        env[0]  = 0; env[1]  = 0; env[2]  = 0; env[3]  = 0; env[4]  = 0;
        wave_addr = 0;
        synced    = 0;
        i2s_shift = 0;
        i2s_din   = 0;
        mix_acc   = 0;
        haas_wr   = 0;
        haas_offset = 6'd17;  // start wide
        tx_sr     = 10'h3FF;   // UART idle high
        tx_bits   = 0;
        tx_div    = 0;
        pkt_state = 0;
        pkt_fly   = 0;
        pkt_sub   = 0;
        pkt_arm   = 0;
    end

    // ── Clocked Logic ────────────────────────────────────────────
    always @(posedge clk) begin
        pwm       <= pwm   + 1'd1;
        timer     <= timer + 1'd1;
        lfsr      <= {lfsr[14:0], fb};
        was_flash <= in_flash;

        // ── Sync detection: set when all flash, clear on disrupt ───
        if (disrupt)
            synced <= 1'b0;
        else if (all_flash)
            synced <= 1'b1;

        // ── Wavetable address setup (one cycle ahead of processing) ──
        case (pwm[2:0])
            3'd0: wave_addr <= tone[0][15:8];
            3'd1: wave_addr <= tone[1][15:8];
            3'd2: wave_addr <= tone[2][15:8];
            3'd3: wave_addr <= tone[3][15:8];
            3'd4: wave_addr <= tone[4][15:8];
            default: ;
        endcase

        if (disrupt) begin
            // Scatter phases with LFSR-derived offsets
            phase[0] <= {lfsr,             16'h0000};
            phase[1] <= {lfsr ^ 16'h3C3C, 16'h3333};
            phase[2] <= {~lfsr,            16'h6666};
            phase[3] <= {lfsr ^ 16'hA5A5, 16'h9999};
            phase[4] <= {lfsr ^ 16'h5A5A, 16'hCCCC};
        end else begin
            phase[0] <= phase[0] + TW0 + coup[0];
            phase[1] <= phase[1] + TW1 + coup[1];
            phase[2] <= phase[2] + TW2 + coup[2];
            phase[3] <= phase[3] + TW3 + coup[3];
            phase[4] <= phase[4] + TW4 + coup[4];
        end

        // ── Audio: serialized tone processing (1 ch/clk, pwm 1–5) ───
        if (pwm[7:3] == 5'd0) begin
            case (pwm[2:0])
                3'd1: begin tone[0]<=tone_nxt; mix_acc<=product;
                    if (ch_bri > ch_env || &timer[11:8]) env[0]<=env_nxt; end
                3'd2: begin tone[1]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (ch_bri > ch_env || &timer[11:8]) env[1]<=env_nxt; end
                3'd3: begin tone[2]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (ch_bri > ch_env || &timer[11:8]) env[2]<=env_nxt; end
                3'd4: begin tone[3]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (ch_bri > ch_env || &timer[11:8]) env[3]<=env_nxt; end
                3'd5: begin tone[4]<=tone_nxt; mix_acc<=mix_acc+product;
                    if (ch_bri > ch_env || &timer[11:8]) env[4]<=env_nxt; end
                default: ;
            endcase
        end

        // Zero-crossing: reset tone phase at flash onset (last-write wins)
        if (flash_rise[0]) tone[0] <= 16'd0;
        if (flash_rise[1]) tone[1] <= 16'd0;
        if (flash_rise[2]) tone[2] <= 16'd0;
        if (flash_rise[3]) tone[3] <= 16'd0;
        if (flash_rise[4]) tone[4] <= 16'd0;

        // ── Haas delay: BRAM write at pwm=7, pointer advance ────────
        if (pwm == 8'd7) begin
            haas_wr <= haas_wr + 1'd1;
            // Gradually adjust Haas offset toward target
            // Synced → narrow (3), Unsynced → wide (17=47 samples)
            if (synced && haas_offset > 6'd3)
                haas_offset <= haas_offset - 6'd1;
            else if (!synced && haas_offset < 6'd17)
                haas_offset <= haas_offset + 6'd1;
        end

        // ── I2S: stereo — Left=direct, Right=Haas delayed ───────
        // LRCLK=pwm[7]: low=Left, high=Right
        if (pwm[1:0] == 2'b00) begin
            if (pwm[6:2] == 5'd0) begin
                if (!pwm[7]) begin
                    // Left channel: direct mix
                    i2s_din   <= audio_l[15];
                    i2s_shift <= {audio_l[14:0], 1'b0};
                end else begin
                    // Right channel: Haas-delayed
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

        // ── UART TX: shift out at baud rate ──────────────────────
        if (tx_bits != 0) begin
            if (tx_div == 7'd103) begin
                tx_div  <= 0;
                tx_sr   <= {1'b1, tx_sr[9:1]};
                tx_bits <= tx_bits - 1'd1;
            end else
                tx_div <= tx_div + 1'd1;
        end

        // ── Telemetry: ~11 Hz derived from existing timer[19] ───
        pkt_arm <= timer[19];

        case (pkt_state)
            PKT_IDLE: begin
                if (timer[19] & ~pkt_arm)       // rising edge
                    pkt_state <= PKT_SYNC;
            end
            PKT_SYNC: begin
                if (tx_bits == 0) begin
                    tx_sr   <= {1'b1, 8'h55, 1'b0};
                    tx_bits <= 4'd10;
                    tx_div  <= 0;
                    pkt_state <= PKT_DATA;
                    pkt_fly <= 0;
                    pkt_sub <= 0;
                end
            end
            PKT_DATA: begin
                if (tx_bits == 0) begin
                    tx_sr   <= {1'b1, tx_byte, 1'b0};
                    tx_bits <= 4'd10;
                    tx_div  <= 0;
                    if (pkt_sub < 2'd2) begin
                        pkt_sub <= pkt_sub + 1'd1;
                    end else if (pkt_fly < 3'd4) begin
                        pkt_fly <= pkt_fly + 1'd1;
                        pkt_sub <= 0;
                    end else
                        pkt_state <= PKT_IDLE;
                end
            end
            default: pkt_state <= PKT_IDLE;
        endcase
    end

endmodule
