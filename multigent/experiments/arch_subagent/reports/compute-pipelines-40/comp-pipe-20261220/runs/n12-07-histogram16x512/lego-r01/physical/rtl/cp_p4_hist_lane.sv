// One lane owns one 512-word table, split into eight 64-word groups.
// All groups clear the same local offset in parallel. No bulk reset on RAM.
// Every accepted beat can add at most one to any counter in this lane.
module cp_p4_hist_lane #(
    parameter int COUNT_W = 13
) (
    input logic clk,
    input logic clear,
    input logic [5:0] clear_addr,
    input logic update,
    input logic [8:0] bin_id,
    input logic scanning,
    input logic [8:0] scan_addr,
    output logic [COUNT_W-1:0] value
);
    logic [5:0] addr_q;
    logic clear_q;
    logic [2:0] group_q, group_d;
    logic high_bank;
    logic [COUNT_W-1:0] data [0:7];
    logic [COUNT_W-1:0] half0,half1;

    // Register the address and corresponding write qualifications together.
    always_ff @(posedge clk) begin
        addr_q <= clear ? clear_addr : (scanning ? scan_addr[5:0] : bin_id[5:0]);
        clear_q <= clear;
        group_q <= scan_addr[8:6];
        group_d <= group_q;
        high_bank <= group_d[2];
    end
    for(genvar b=0;b<8;b++) begin : bank
        (* ram_style="distributed" *) logic [COUNT_W-1:0] mem [0:63];
        logic write_q;
        // Asynchronous read with same-edge synchronous write. Consecutive
        // events for one address see the just-written count on the next edge.
        wire [COUNT_W-1:0] current = mem[addr_q];
        always_ff @(posedge clk) begin
            write_q <= clear || (update && bin_id[8:6]==3'(b));
            if(write_q) mem[addr_q] <= clear_q ? '0 : current + 1'b1;
            data[b] <= current;
        end
    end

    // A scan samples the word one edge after address issue. Register a
    // 4:1 select in each half before the last 2:1 mux. Same split for tags.
    always_ff @(posedge clk) begin
        half0 <= data[{1'b0,group_d[1:0]}];
        half1 <= data[{1'b1,group_d[1:0]}];
        value <= high_bank ? half1 : half0;
    end
endmodule
