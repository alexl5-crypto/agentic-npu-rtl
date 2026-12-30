// Two registered entries. A downstream stall can leave one accepted beat in
// flight after the head fills. The skid entry holds that beat.
module cp_elastic_stage #(
    parameter int DATA_W = 32
) (
    input  logic              clk,
    input  logic              rst,
    input  logic              in_valid,
    output logic              in_ready,
    input  logic [DATA_W-1:0] in_data,
    output logic              out_valid,
    input  logic              out_ready,
    output logic [DATA_W-1:0] out_data
);
    logic head_valid, skid_valid;
    logic [DATA_W-1:0] head, skid;
    logic push, pop;

    assign in_ready  = !rst && !skid_valid;
    assign out_valid = !rst && head_valid;
    assign out_data  = head;
    assign push      = in_valid && in_ready;
    assign pop       = out_valid && out_ready;

    always_ff @(posedge clk) begin
        if (rst) begin
            head_valid <= 1'b0;
            skid_valid <= 1'b0;
        end else begin
            case ({push, pop})
                2'b10: begin
                    if (head_valid)
                        skid_valid <= 1'b1;
                    head_valid <= 1'b1;
                end
                2'b01: begin
                    head_valid <= skid_valid;
                    skid_valid <= 1'b0;
                end
                default: ;
            endcase
        end
    end

    // Payload bits have meaning only when their corresponding valid is set.
    always_ff @(posedge clk) begin
        if (pop && skid_valid)
            head <= skid;
        else if (push && (!head_valid || pop))
            head <= in_data;

        if (push && head_valid && !pop)
            skid <= in_data;
    end
endmodule
