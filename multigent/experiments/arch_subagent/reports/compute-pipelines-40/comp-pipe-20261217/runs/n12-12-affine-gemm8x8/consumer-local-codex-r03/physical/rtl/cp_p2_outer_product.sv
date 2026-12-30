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
            // Keep the signed 9x9 multiplier and its original product stage.
            // Isolate the feedback adder in a fabric-only leaf so its first
            // product selection cannot become a DSP OPMODE transition.
            (* use_dsp="yes" *) logic signed [PRODUCT_W-1:0] product_q;
            always_ff @(posedge clk) product_q<=a*b;
            (* keep_hierarchy="yes" *)
            cp_p2_fabric_accumulator #(.PRODUCT_W(PRODUCT_W),.ACC_W(ACC_W)) accumulator (
                .clk, .valid(val_q), .first(first_q), .product(product_q),
                .sum_q(sums_flat[(r*COLS+c)*ACC_W+:ACC_W])
            );
        end
    end
endmodule

// This is the same single accumulation register as r02. Only the inferred
// arithmetic resource and synthesis boundary change. The first valid product
// replaces previous state. The result holds while the drain reads the array.
(* use_dsp="no", keep_hierarchy="yes" *)
module cp_p2_fabric_accumulator #(
    parameter int PRODUCT_W=18, ACC_W=25
) (
    input  logic clk,valid,first,
    input  logic signed [PRODUCT_W-1:0] product,
    output logic signed [ACC_W-1:0] sum_q
);
    wire signed [ACC_W-1:0] term={{(ACC_W-PRODUCT_W){product[PRODUCT_W-1]}},product};
    (* use_dsp="no" *) wire signed [ACC_W-1:0] next_sum;
    assign next_sum=(first ? {ACC_W{1'b0}} : sum_q) + term;
    always_ff @(posedge clk) begin
        if(valid) sum_q<=next_sum;
    end
endmodule
