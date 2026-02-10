// Behavioral model of iCE40 SB_RAM40_4K for Verilator simulation
// Mode 0 only (256x16), single-port read/write
module SB_RAM40_4K #(
    parameter WRITE_MODE = 0,
    parameter READ_MODE  = 0,
    parameter [255:0] INIT_0 = 256'h0,
    parameter [255:0] INIT_1 = 256'h0,
    parameter [255:0] INIT_2 = 256'h0,
    parameter [255:0] INIT_3 = 256'h0,
    parameter [255:0] INIT_4 = 256'h0,
    parameter [255:0] INIT_5 = 256'h0,
    parameter [255:0] INIT_6 = 256'h0,
    parameter [255:0] INIT_7 = 256'h0,
    parameter [255:0] INIT_8 = 256'h0,
    parameter [255:0] INIT_9 = 256'h0,
    parameter [255:0] INIT_A = 256'h0,
    parameter [255:0] INIT_B = 256'h0,
    parameter [255:0] INIT_C = 256'h0,
    parameter [255:0] INIT_D = 256'h0,
    parameter [255:0] INIT_E = 256'h0,
    parameter [255:0] INIT_F = 256'h0
) (
    output reg [15:0] RDATA,
    input  wire [10:0] RADDR,
    input  wire RCLK, RCLKE, RE,
    input  wire [15:0] WDATA,
    input  wire [10:0] WADDR,
    input  wire WCLK, WCLKE, WE
);
    // 256x16 storage
    reg [15:0] mem [0:255];

    // Unpack INIT parameters into memory
    integer i;
    initial begin
        for (i = 0; i < 16; i = i + 1) begin
            mem[i]       = INIT_0[i*16 +: 16];
            mem[16  + i] = INIT_1[i*16 +: 16];
            mem[32  + i] = INIT_2[i*16 +: 16];
            mem[48  + i] = INIT_3[i*16 +: 16];
            mem[64  + i] = INIT_4[i*16 +: 16];
            mem[80  + i] = INIT_5[i*16 +: 16];
            mem[96  + i] = INIT_6[i*16 +: 16];
            mem[112 + i] = INIT_7[i*16 +: 16];
            mem[128 + i] = INIT_8[i*16 +: 16];
            mem[144 + i] = INIT_9[i*16 +: 16];
            mem[160 + i] = INIT_A[i*16 +: 16];
            mem[176 + i] = INIT_B[i*16 +: 16];
            mem[192 + i] = INIT_C[i*16 +: 16];
            mem[208 + i] = INIT_D[i*16 +: 16];
            mem[224 + i] = INIT_E[i*16 +: 16];
            mem[240 + i] = INIT_F[i*16 +: 16];
        end
    end

    // Read port (mode 0: addr in bits [7:0])
    always @(posedge RCLK)
        if (RCLKE && RE)
            RDATA <= mem[RADDR[7:0]];

    // Write port (mode 0: addr in bits [7:0])
    always @(posedge WCLK)
        if (WCLKE && WE)
            mem[WADDR[7:0]] <= WDATA;
endmodule
