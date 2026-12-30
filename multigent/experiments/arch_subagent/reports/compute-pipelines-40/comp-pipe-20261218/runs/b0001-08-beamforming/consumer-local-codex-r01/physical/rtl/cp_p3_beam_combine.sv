// Scan eight row groups independently, one row within each per clock.
// Delay the local row address alongside the data through the final add/sub.
module cp_p3_beam_combine (
    input logic clk, rst, full_launch, all_done,
    output logic [2:0] scan_row,
    input logic [383:0] scan0, scan1, scan2, scan3,
    output logic valid, scanning,
    input logic snapshot,
    input logic [5:0] read_row,
    output logic signed [48:0] real_value, imag_value
);
    logic pending;
    logic [2:0] stage_valid;
    logic [2:0] row_q [3];
    wire take = (pending && all_done) || scanning;
    logic [2:0] held_group;
    logic signed [48:0] real_leaf [8], imag_leaf [8];
    assign real_value = real_leaf[held_group];
    assign imag_value = imag_leaf[held_group];
    always_ff @(posedge clk) begin
        if (snapshot) held_group <= read_row[5:3];
        row_q[0] <= scan_row;
        row_q[1] <= row_q[0];
        row_q[2] <= row_q[1];
        if (rst) begin
            valid <= 0; pending <= 0; scanning <= 0; scan_row <= 0; stage_valid <= 0;
        end else begin
            stage_valid <= {stage_valid[1:0],take};
            if (take) begin
                pending <= 0;
                scanning <= (scan_row != 7);
                scan_row <= scan_row + 1'b1;
            end
            if (stage_valid[2] && row_q[2]==7 && !pending) valid <= 1;
            if (full_launch) begin pending <= 1; valid <= 0; end
        end
    end
    for (genvar g=0;g<8;g++) begin : g_pair
        logic signed [47:0] p0,p1,p2,p3;
        (* use_dsp="no" *) logic signed [48:0] sub_q, add_q;
        logic signed [48:0] re [8], im [8];
        always_ff @(posedge clk) begin
            p0 <= scan0[g*48+:48]; p1 <= scan1[g*48+:48];
            p2 <= scan2[g*48+:48]; p3 <= scan3[g*48+:48];
            sub_q <= 49'(p0) - 49'(p1);
            add_q <= 49'(p2) + 49'(p3);
            if (stage_valid[2]) begin
                re[row_q[2]] <= sub_q;
                im[row_q[2]] <= add_q;
            end
            if (snapshot) begin
                real_leaf[g] <= re[read_row[2:0]];
                imag_leaf[g] <= im[read_row[2:0]];
            end
        end
    end
endmodule
