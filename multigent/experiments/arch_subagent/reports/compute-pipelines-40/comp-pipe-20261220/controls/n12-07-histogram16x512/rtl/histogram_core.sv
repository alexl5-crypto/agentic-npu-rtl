module histogram_core #(
    parameter int LANES = 16,
    parameter int NUM_BINS = 512,
    parameter int BIN_WIDTH = 9,
    parameter int COUNT_WIDTH = 32
) (
    input  logic                       clk,
    input  logic                       rst,
    input  logic                       clear_pulse,
    input  logic                       update_fire,
    input  logic [LANES*BIN_WIDTH-1:0] update_bins,
    input  logic [LANES-1:0]          update_keep,
    input  logic [BIN_WIDTH-1:0]      rd_addr,
    output logic [COUNT_WIDTH-1:0]    rd_count
);

    localparam int ADD_W = (LANES <= 1) ? 1 : $clog2(LANES + 1);

    logic [COUNT_WIDTH-1:0] hist_count [0:NUM_BINS-1];
    logic [ADD_W-1:0]       bin_add    [0:NUM_BINS-1];

    integer b, l;
    logic [BIN_WIDTH-1:0] lane_bin;

    always_comb begin
        for (b = 0; b < NUM_BINS; b = b + 1) begin
            bin_add[b] = '0;
            for (l = 0; l < LANES; l = l + 1) begin
                lane_bin = update_bins[(l*BIN_WIDTH) +: BIN_WIDTH];
                if (update_keep[l] && (lane_bin == b[BIN_WIDTH-1:0])) begin
                    bin_add[b] = bin_add[b] + {{(ADD_W-1){1'b0}}, 1'b1};
                end
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            for (b = 0; b < NUM_BINS; b = b + 1) begin
                hist_count[b] <= '0;
            end
        end else if (clear_pulse) begin
            for (b = 0; b < NUM_BINS; b = b + 1) begin
                hist_count[b] <= '0;
            end
        end else if (update_fire) begin
            for (b = 0; b < NUM_BINS; b = b + 1) begin
                if (bin_add[b] != '0) begin
                    hist_count[b] <= hist_count[b] + {{(COUNT_WIDTH-ADD_W){1'b0}}, bin_add[b]};
                end
            end
        end
    end

    always_comb begin
        if (rd_addr < NUM_BINS[BIN_WIDTH-1:0]) begin
            rd_count = hist_count[rd_addr];
        end else begin
            rd_count = '0;
        end
    end

endmodule
