`timescale 1ns/1ps

module tb_qkv_read_locality;
    localparam int M = 5, N = 6, K = 7;
    localparam int ENGINES = 3;
    localparam int RUN_CYCLES = M + N + K;

    logic clk = 0;
    always #5 clk = ~clk;
    logic rst, load_valid, load_ready, load_bank_sel, load_group_idx;
    logic [511:0] load_data;
    logic [1:0] load_engine_sel, load_operand_sel;
    logic [10:0] load_addr;
    logic start_valid, start_ready;
    logic [7:0] start_payload;
    logic read_req_valid, read_req_ready;
    logic [12:0] read_req_payload;
    logic read_rsp_valid, read_rsp_ready, read_rsp_error;
    logic [63:0] read_rsp_payload;
    logic [ENGINES-1:0] eng_busy, eng_done;
    logic error_sticky;

    b0001_01_qkv_top #(.P_M(M), .P_N(N), .P_K(K)) dut (.*);

    typedef struct packed {
        logic error;
        logic [63:0] data;
        logic [12:0] coord;
    } response_t;
    response_t expected[$];
    logic issue_error;
    logic [63:0] issue_data;
    logic sticky_expected;
    logic blocked_response;
    logic [64:0] held_response;
    int accepted = 0, returned = 0;

    function automatic shortint a_value(input int job, row, k);
        return shortint'(job * 13 + row * 3 - k * 5);
    endfunction

    function automatic shortint b_value(input int job, engine, k, col);
        return shortint'(k * 7 - job * 19 - engine * 31 + col * 11);
    endfunction

    function automatic logic [63:0] expected_sum(input int job, engine, row, col);
        longint signed total;
        total = 0;
        for (int k = 0; k < K; k++)
            total += longint'(a_value(job,row,k)) * longint'(b_value(job,engine,k,col));
        return 64'(total);
    endfunction

    always @(posedge clk) begin
        response_t response;
        if (rst) begin
            if (read_rsp_valid !== 1'b0)
                $fatal(1, "read response valid during reset");
            expected.delete();
            sticky_expected = 0;
            blocked_response = 0;
        end else begin
            // The sticky flag is visible by the next observation edge for
            // every earlier accepted error, independent of response stalls.
            if (error_sticky !== sticky_expected)
                $fatal(1, "sticky error visibility changed got=%b expected=%b", error_sticky, sticky_expected);
            if (blocked_response &&
                (read_rsp_valid !== 1'b1 || {read_rsp_error,read_rsp_payload} !== held_response))
                $fatal(1, "stalled QKV response changed");
            blocked_response = read_rsp_valid && !read_rsp_ready;
            held_response = {read_rsp_error,read_rsp_payload};
            if (read_rsp_valid && read_rsp_ready) begin
                if (expected.size() == 0) $fatal(1, "unexpected QKV response");
                response = expected.pop_front();
                if ({read_rsp_error,read_rsp_payload} !== {response.error,response.data})
                    $fatal(1, "read coord=%h got=%0d/%b expected=%0d/%b",
                           response.coord, $signed(read_rsp_payload), read_rsp_error,
                           $signed(response.data), response.error);
                returned++;
            end
            if (read_req_valid && read_req_ready) begin
                expected.push_back('{issue_error,issue_data,read_req_payload});
                sticky_expected = sticky_expected || issue_error;
                accepted++;
            end
        end
    end

    task automatic load_word(
        input int engine, operand, address,
        input logic [511:0] beat
    );
        load_valid = 1;
        load_engine_sel = 2'(engine);
        load_operand_sel = 2'(operand);
        load_addr = 11'(address);
        load_data = beat;
        do @(posedge clk); while (!load_ready);
        @(negedge clk);
    endtask

    task automatic load_operands(input int job);
        logic [511:0] beat;
        for (int k = 0; k < K; k++) begin
            beat = '0;
            for (int r = 0; r < M; r++) beat[r*16 +: 16] = a_value(job,r,k);
            load_word(3,0,k,beat);
            for (int e = 0; e < ENGINES; e++) begin
                beat = '0;
                for (int c = 0; c < N; c++) beat[c*16 +: 16] = b_value(job,e,k,c);
                load_word(e,1,k,beat);
            end
        end
        load_valid = 0;
    endtask

    task automatic offer_read(
        input int engine, row, col, job,
        input logic want_error
    );
        read_req_valid = 1;
        read_req_payload = {2'(engine),5'(row),6'(col)};
        issue_error = want_error;
        issue_data = want_error ? '0 : expected_sum(job,engine,row,col);
        @(posedge clk);
        if (!read_req_ready) $fatal(1, "credit available but request blocked");
        if (start_valid && !start_ready) $fatal(1, "simultaneous start blocked");
        @(negedge clk);
        read_req_valid = 0;
    endtask

    initial begin
        rst = 1; load_valid = 0; load_data = '0; load_engine_sel = '0; load_operand_sel = '0;
        load_bank_sel = 0; load_group_idx = 0; load_addr = '0; start_valid = 0;
        start_payload = '0; read_req_valid = 0; read_req_payload = '0; read_rsp_ready = 0;
        issue_error = 0; issue_data = '0;
        repeat (3) @(negedge clk);
        rst = 0;
        load_operands(1);
        start_payload = 8'h0f;
        start_valid = 1;
        @(posedge clk);
        if (!start_ready) $fatal(1, "initial start blocked");
        @(negedge clk);
        start_valid = 0;
        if (eng_busy !== 3'b111) $fatal(1, "initial compute must start all three engines");
        repeat (RUN_CYCLES) @(negedge clk);
        if (eng_done !== 3'b111 || eng_busy !== '0) $fatal(1, "initial compute cadence changed");

        // Replace operands in place while preserving the old accumulators.
        // Engine 1 accepts a read on the exact edge that also restarts it.
        load_operands(2);
        start_payload = 8'h0a;
        start_valid = 1;
        offer_read(1, M-1, N-1, 1, 0);
        start_valid = 0;
        if (eng_busy !== 3'b010) $fatal(1, "restart targeted wrong engine or cycle");
        offer_read(1, M-1, N-1, 1, 1);
        offer_read(0, M-1, N-2, 1, 0);
        offer_read(2, M, 0, 1, 1);
        offer_read(2, 0, N, 1, 1);
        offer_read(3, 0, 0, 1, 1);
        offer_read(2, M-2, N-1, 1, 0);

        repeat (RUN_CYCLES-7) @(negedge clk);
        if (eng_busy !== 3'b010) $fatal(1, "restart terminated before its final active edge");
        // Acceptance samples old busy high on the final active edge.
        offer_read(1, M-1, N-1, 2, 1);
        if (eng_busy !== '0 || eng_done !== 3'b111) $fatal(1, "restart completion cadence changed");
        offer_read(1, M-1, N-1, 2, 0);
        offer_read(0, 0, N-1, 1, 0);
        if (!read_rsp_valid) $fatal(1, "no held response after ingress burst");
        read_rsp_ready = 1;
        repeat (32) @(negedge clk);
        if (accepted != 10 || returned != 10 || expected.size() != 0 || !error_sticky)
            $fatal(1, "coverage or drain mismatch accepted=%0d returned=%0d", accepted, returned);
        $display("PASS QKV locality: 10 ordered reads, restart-edge snapshot, busy and completion boundaries, stalled responses");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "QKV locality timeout");
    end
endmodule
