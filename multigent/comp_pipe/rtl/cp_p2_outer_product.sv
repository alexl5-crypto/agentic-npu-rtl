// Parallel outer-product update, one depth position per valid input.
// Launch begins a new dot product by replacing the old sum on the first
// product. The sum is held after the last valid and has no forced reset.
module cp_p2_outer_product #(
    parameter int ROWS=8, COLS=8, SAMPLE_W=9, ACC_W=25
) (
    input logic clk,rst,
    input logic in_valid, in_first, in_last,
    input logic [ROWS*SAMPLE_W-1:0] row_data,
    input logic [COLS*SAMPLE_W-1:0] col_data,
    output logic sums_ready,
    output logic [ROWS*COLS*ACC_W-1:0] sums_flat
);
    localparam int PRODUCT_W=2*SAMPLE_W;
    logic val_q, last_q, first_q;
    always_ff @(posedge clk) begin
        val_q<=!rst && in_valid;
        last_q<=in_last;
        first_q<=in_first;
        sums_ready<=!rst && val_q && last_q;
    end
    for(genvar r=0;r<ROWS;r++) begin : row_lane
        for(genvar c=0;c<COLS;c++) begin : col_lane
            wire signed [SAMPLE_W-1:0] a=$signed(row_data[r*SAMPLE_W+:SAMPLE_W]);
            wire signed [SAMPLE_W-1:0] b=$signed(col_data[c*SAMPLE_W+:SAMPLE_W]);
            (* use_dsp="yes" *) logic signed [PRODUCT_W-1:0] product_q;
            logic signed [ACC_W-1:0] sum_q;
            wire signed [ACC_W-1:0] term={{(ACC_W-PRODUCT_W){product_q[PRODUCT_W-1]}},product_q};
            always_ff @(posedge clk) begin
                product_q<=a*b;
                if(val_q) sum_q<=first_q?term:sum_q+term;
            end
            assign sums_flat[(r*COLS+c)*ACC_W+:ACC_W]=sum_q;
        end
    end
endmodule
