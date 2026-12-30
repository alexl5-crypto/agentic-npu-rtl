`timescale 1ns/1ps
module gather_profile #(parameter int LANES = 1, parameter int ITEMS = 128) (
    input logic clk, rst,
    output logic done
);
    localparam int LATENCY = 3 + $clog2(LANES);
    logic in_valid;
    logic [LANES-1:0] in_lane_valid;
    logic [LANES*5-1:0] in_nz_addr, nz_addr;
    logic [LANES*4-1:0] nz_col, x_addr;
    logic [LANES*8-1:0] nz_value, x_value;
    logic [7:0] in_meta, out_meta;
    logic out_valid;
    logic signed [23:0] out_sum;

    cp_csr_gather_sum #(.LANES(LANES), .NZ_ADDR_W(5), .COL_W(4), .DATA_W(8), .ACC_W(24), .META_W(8)) dut (.*);

    // Independent synthetic random-access operands. Different patterns aid lane
    // and register misalignment detection when every active request is distinct.
    function automatic int column(input int addr);
        return (addr*11 + 3) % 16;
    endfunction
    function automatic int coefficient(input int addr);
        return addr*7 - 128;
    endfunction
    function automatic int vector_word(input int col);
        return 127 - col*17;
    endfunction
    for (genvar i = 0; i < LANES; i++) begin : g_ports
        assign nz_col[4*i +: 4] = 4'(column(int'(nz_addr[5*i +: 5])));
        assign nz_value[8*i +: 8] = 8'(coefficient(int'(nz_addr[5*i +: 5])));
        assign x_value[8*i +: 8] = 8'(vector_word(int'(x_addr[4*i +: 4])));
    end

    initial begin
        int expected[ITEMS];
        bit valid[ITEMS];
        int addr;
        in_valid = 0;
        in_lane_valid = 0;
        in_nz_addr = 0;
        in_meta = 0;
        done = 0;
        @(negedge rst);
        for (int n = 0; n < ITEMS + LATENCY; n++) begin
            @(negedge clk);
            in_valid = n < ITEMS && n % 13 != 5;
            in_meta = 8'(n);
            if (n < ITEMS) begin
                valid[n] = in_valid;
                expected[n] = 0;
            end
            for (int lane = 0; lane < LANES; lane++) begin
                addr = (n*3 + lane*7) % 32;
                in_nz_addr[lane*5 +: 5] = 5'(addr);
                in_lane_valid[lane] = (n+lane) % 9 > 1;
                if (n < ITEMS && in_lane_valid[lane])
                    expected[n] += coefficient(addr) * vector_word(column(addr));
            end
            @(posedge clk);
            #1;
            if (n < LATENCY) begin
                if (out_valid) $fatal(1, "Profile %0d early result", LANES);
            end else begin
                if (out_valid !== valid[n-LATENCY])
                    $fatal(1, "Profile %0d invalid latency for batch %0d", LANES, n-LATENCY);
                if (out_valid && (out_meta !== 8'(n-LATENCY) || out_sum !== 24'(expected[n-LATENCY])))
                    $fatal(1, "Profile %0d batch %0d incorrect output", LANES, n-LATENCY);
            end
        end
        done = 1;
    end
endmodule

module tb_csr_gather_profiles;
    logic clk = 0, rst = 1;
    logic done_one, done_three, done_eight;
    always #5 clk = !clk;
    gather_profile #(.LANES(1)) p1(clk, rst, done_one);
    gather_profile #(.LANES(3)) p3(clk, rst, done_three);
    gather_profile #(.LANES(8)) p8(clk, rst, done_eight);
    initial begin
        repeat(3) @(negedge clk);
        rst = 0;
        wait(done_one && done_three && done_eight);
        $display("PASS CSR gather profiles: 1, 3 and 8 lanes with exact sums, masks, metadata and declared latency");
        $finish;
    end
endmodule
