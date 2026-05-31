`timescale 1ns/1ps

module apb_mux #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter SLAVE_NUM  = 4,
    parameter [SLAVE_NUM*ADDR_WIDTH-1:0] SLAVE_BASE_ADDR = {SLAVE_NUM{{ADDR_WIDTH{1'b0}}}},
    parameter [SLAVE_NUM*ADDR_WIDTH-1:0] SLAVE_ADDR_MASK = {SLAVE_NUM{{ADDR_WIDTH{1'b1}}}}
) (
    input  wire                            pclk_i,
    input  wire                            presetn_i,

    input  wire [ADDR_WIDTH-1:0]           master_paddr_i,
    input  wire                            master_psel_i,
    input  wire                            master_penable_i,
    input  wire                            master_pwrite_i,
    input  wire [DATA_WIDTH-1:0]           master_pwdata_i,
    input  wire [(DATA_WIDTH/8)-1:0]       master_pstrb_i,
    input  wire [2:0]                      master_pprot_i,
    output reg  [DATA_WIDTH-1:0]           master_prdata_o,
    output reg                             master_pready_o,
    output reg                             master_pslverr_o,

    output reg  [SLAVE_NUM*ADDR_WIDTH-1:0] paddr_o,
    output reg  [SLAVE_NUM-1:0]            psel_o,
    output reg  [SLAVE_NUM-1:0]            penable_o,
    output reg  [SLAVE_NUM-1:0]            pwrite_o,
    output reg  [SLAVE_NUM*DATA_WIDTH-1:0] pwdata_o,
    output reg  [SLAVE_NUM*(DATA_WIDTH/8)-1:0] pstrb_o,
    output reg  [SLAVE_NUM*3-1:0]          pprot_o,
    input  wire [SLAVE_NUM*DATA_WIDTH-1:0] prdata_i,
    input  wire [SLAVE_NUM-1:0]            pready_i,
    input  wire [SLAVE_NUM-1:0]            pslverr_i
);

    localparam STRB_WIDTH = DATA_WIDTH / 8;
    localparam ST_IDLE    = 2'd0;
    localparam ST_SETUP   = 2'd1;
    localparam ST_ACCESS  = 2'd2;
    localparam ST_RESP    = 2'd3;

    reg [1:0]            state;
    reg [SLAVE_NUM-1:0] active_sel;
    integer             active_idx;

    reg [SLAVE_NUM-1:0] decoded_sel;
    reg                 decoded_hit;
    integer             decoded_idx;
    integer             i;

    always @(posedge pclk_i or negedge presetn_i) begin
        if (!presetn_i) begin
            state      <= ST_IDLE;
            active_sel <= {SLAVE_NUM{1'b0}};
            active_idx <= 0;
            master_prdata_o  <= {DATA_WIDTH{1'b0}};
            master_pready_o  <= 1'b1;
            master_pslverr_o <= 1'b0;
            paddr_o    <= {SLAVE_NUM*ADDR_WIDTH{1'b0}};
            psel_o     <= {SLAVE_NUM{1'b0}};
            penable_o  <= {SLAVE_NUM{1'b0}};
            pwrite_o   <= {SLAVE_NUM{1'b0}};
            pwdata_o   <= {SLAVE_NUM*DATA_WIDTH{1'b0}};
            pstrb_o    <= {SLAVE_NUM*STRB_WIDTH{1'b0}};
            pprot_o    <= {SLAVE_NUM*3{1'b0}};
        end else begin
            case (state)
                ST_IDLE: begin
                    master_prdata_o  <= {DATA_WIDTH{1'b0}};
                    master_pready_o  <= 1'b1;
                    master_pslverr_o <= 1'b0;
                    psel_o     <= {SLAVE_NUM{1'b0}};
                    penable_o  <= {SLAVE_NUM{1'b0}};

                    if (master_psel_i && !master_penable_i) begin
                        decoded_sel = {SLAVE_NUM{1'b0}};
                        decoded_hit = 1'b0;
                        decoded_idx = 0;

                        for (i = 0; i < SLAVE_NUM; i = i + 1) begin
                            if (!decoded_hit &&
                                ((master_paddr_i & SLAVE_ADDR_MASK[i*ADDR_WIDTH +: ADDR_WIDTH]) ==
                                 (SLAVE_BASE_ADDR[i*ADDR_WIDTH +: ADDR_WIDTH] &
                                  SLAVE_ADDR_MASK[i*ADDR_WIDTH +: ADDR_WIDTH]))) begin
                                decoded_sel[i] = 1'b1;
                                decoded_hit    = 1'b1;
                                decoded_idx    = i;
                            end
                        end

                        if (decoded_hit) begin
                            active_sel <= decoded_sel;
                            active_idx <= decoded_idx;
                            master_pready_o <= 1'b0;

                            for (i = 0; i < SLAVE_NUM; i = i + 1) begin
                                paddr_o[i*ADDR_WIDTH +: ADDR_WIDTH] <= master_paddr_i;
                                pwrite_o[i] <= master_pwrite_i;
                                pwdata_o[i*DATA_WIDTH +: DATA_WIDTH] <= master_pwdata_i;
                                pstrb_o[i*STRB_WIDTH +: STRB_WIDTH] <= master_pstrb_i;
                                pprot_o[i*3 +: 3] <= master_pprot_i;
                            end

                            psel_o    <= decoded_sel;
                            penable_o <= {SLAVE_NUM{1'b0}};
                            state     <= ST_SETUP;
                        end else begin
                            active_sel <= {SLAVE_NUM{1'b0}};
                            active_idx <= 0;
                            master_prdata_o  <= {DATA_WIDTH{1'b0}};
                            master_pready_o  <= 1'b1;
                            master_pslverr_o <= 1'b1;
                            psel_o     <= {SLAVE_NUM{1'b0}};
                            penable_o  <= {SLAVE_NUM{1'b0}};
                            state      <= ST_RESP;
                        end
                    end
                end

                ST_SETUP: begin
                    psel_o     <= active_sel;
                    penable_o  <= active_sel;
                    master_pready_o  <= 1'b0;
                    master_pslverr_o <= 1'b0;
                    state      <= ST_ACCESS;
                end

                ST_ACCESS: begin
                    psel_o    <= active_sel;
                    penable_o <= active_sel;

                    if (pready_i[active_idx]) begin
                        master_prdata_o  <= prdata_i[active_idx*DATA_WIDTH +: DATA_WIDTH];
                        master_pready_o  <= 1'b1;
                        master_pslverr_o <= pslverr_i[active_idx];
                        psel_o    <= {SLAVE_NUM{1'b0}};
                        penable_o <= {SLAVE_NUM{1'b0}};
                        state     <= ST_RESP;
                    end else begin
                        master_pready_o  <= 1'b0;
                        master_pslverr_o <= 1'b0;
                    end
                end

                ST_RESP: begin
                    master_prdata_o  <= {DATA_WIDTH{1'b0}};
                    master_pready_o  <= 1'b1;
                    master_pslverr_o <= 1'b0;
                    psel_o     <= {SLAVE_NUM{1'b0}};
                    penable_o  <= {SLAVE_NUM{1'b0}};
                    active_sel <= {SLAVE_NUM{1'b0}};
                    active_idx <= 0;
                    state      <= ST_IDLE;
                end

                default: begin
                    state <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
