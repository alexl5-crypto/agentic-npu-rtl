`timescale 1ns/1ps

// Independent public-interface scoreboard for the archived batch-1 prompt.
// Override dimensions for a quick directed case or use the full archived tile.
module tb_qkv #(
    parameter int M = 32, N = 48, K = 64,
    parameter int JOBS = 2
);
    localparam int ENGINES = 3;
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
        logic [63:0] value;
        logic error;
        int epoch;
        logic [12:0] coord;
    } expected_t;
    expected_t pending[$];
    bit read_fire, blocked_response;
    logic [64:0] held;
    int cycle = 0, epoch = 0, checked = 0;

    function automatic shortint a_value(input int job_id, row, k);
        if (k == K-1)
            return shortint'(30100 + row + job_id*37);
        return shortint'(((job_id*7 + row*13 + k*29) % 101) - 50);
    endfunction

    function automatic shortint b_value(input int job_id, engine, k, col);
        if (k == K-1)
            return shortint'(-30600 + engine*101 - col*17 + job_id*37);
        return shortint'(((job_id*11 + engine*31 + col*17 + k*43) % 119) - 59);
    endfunction

    function automatic expected_t golden(input logic [12:0] coordinate, input int job_id);
        expected_t expected;
        int e, r, c;
        longint signed total;
        e = int'(coordinate[12:11]);
        r = int'(coordinate[10:6]);
        c = int'(coordinate[5:0]);
        total = 0;
        expected.coord = coordinate;
        expected.epoch = job_id;
        expected.error = e >= ENGINES || r >= M || c >= N;
        if (!expected.error) begin
            for (int k = 0; k < K; k++)
                total += longint'(a_value(job_id,r,k)) * longint'(b_value(job_id,e,k,c));
        end
        expected.value = 64'(total);
        return expected;
    endfunction

    always @(posedge clk) begin
        expected_t answer;
        cycle++;
        read_fire = !rst && read_req_valid && read_req_ready;
        if (rst) begin
            if (read_rsp_valid !== 1'b0)
                $fatal(1, "QKV produced valid during reset");
            pending.delete();
            blocked_response = 0;
        end else begin
            if (blocked_response &&
                (read_rsp_valid !== 1'b1 || {read_rsp_error,read_rsp_payload} !== held))
                $fatal(1, "QKV response changed while stalled");
            blocked_response = read_rsp_valid && !read_rsp_ready;
            held = {read_rsp_error,read_rsp_payload};

            if (read_rsp_valid && read_rsp_ready) begin
                if (pending.size() == 0)
                    $fatal(1, "unexpected QKV response");
                answer = pending.pop_front();
                if ({read_rsp_error,read_rsp_payload} !== {answer.error,answer.value})
                    $fatal(1, "QKV mismatch job=%0d engine=%d row=%d col=%d got=%0d/%b expected=%0d/%b",
                           answer.epoch, answer.coord[12:11], answer.coord[10:6], answer.coord[5:0],
                           $signed(read_rsp_payload), read_rsp_error, $signed(answer.value), answer.error);
                checked++;
            end
            if (read_fire)
                pending.push_back(golden(read_req_payload, epoch));
        end
    end

    task automatic load_word(
        input int engine, operand, group, address,
        input logic [511:0] beat
    );
        load_valid = 1;
        load_engine_sel = 2'(engine);
        load_operand_sel = 2'(operand);
        load_group_idx = 1'(group);
        load_addr = 11'(address);
        load_data = beat;
        do @(posedge clk); while (!load_ready);
        @(negedge clk);
    endtask

    task automatic load_operands(input int job_id);
        logic [511:0] beat;
        for (int k = 0; k < K; k++) begin
            beat = '0;
            for (int r = 0; r < M; r++)
                beat[r*16 +: 16] = a_value(job_id,r,k);
            load_word(3,0,0,k,beat);
            for (int e = 0; e < ENGINES; e++) begin
                for (int group = 0; group < ((N + 31) / 32); group++) begin
                    beat = '0;
                    for (int lane = 0; lane < 32; lane++)
                        if ((group*32+lane) < N)
                            beat[lane*16 +: 16] = b_value(job_id,e,k,group*32+lane);
                    load_word(e,1,group,k,beat);
                end
            end
        end
        load_valid = 0;
    endtask

    task automatic start_and_wait;
        start_payload = 8'h0f; // engines 0/1/2, clear accumulators, bank zero
        start_valid = 1;
        do @(posedge clk); while (!start_ready);
        @(negedge clk);
        start_valid = 0;
        if (eng_busy !== 3'b111)
            $fatal(1, "the prompt requires simultaneous engines");
        for (int t=0; t<K+M+N+8 && eng_done!==3'b111; t++)
            @(negedge clk);
        if (eng_done!==3'b111 || eng_busy!==3'b000)
            $fatal(1, "simultaneous QKV engines failed to finish");
    endtask

    task automatic read_all;
        int request_no, slot, engine;
        request_no = 0;
        read_req_valid = 1;
        while (request_no < ENGINES*M*N) begin
            engine = request_no % ENGINES;
            slot = request_no / ENGINES;
            // Rotate columns differently for the three engines. A response
            // one transaction out of step returns a different signed sum.
            read_req_payload = {2'(engine), 5'(slot/N), 6'((slot + engine*7)%N)};
            do begin
                read_rsp_ready = (cycle % 113 > 39);
                @(negedge clk);
            end while (!read_fire);
            request_no++;
        end
        read_req_valid = 0;
        read_rsp_ready = 1;
        repeat (64) @(negedge clk);
        if (pending.size() != 0)
            $fatal(1, "QKV did not drain accepted responses");
    endtask

    initial begin
        rst=1; load_valid=0; load_data='0; load_engine_sel='0; load_operand_sel='0;
        load_bank_sel=0; load_group_idx=0; load_addr='0; start_valid=0;
        start_payload='0; read_req_valid=0; read_req_payload='0; read_rsp_ready=0;
        repeat (3) @(negedge clk);
        rst=0;
        for (int job_id = 1; job_id <= JOBS; job_id++) begin
            epoch = job_id;
            load_operands(job_id);
            start_and_wait();
            read_all();
            if (error_sticky !== 1'b0)
                $fatal(1, "QKV flagged valid workload traffic");
        end

        // Verify an invalid address response, then reset an accepted blocked
        // read so neither credit state nor pending metadata can leak.
        read_req_valid = 1;
        read_req_payload = {2'b11, 5'b0, 6'b0};
        do @(negedge clk); while (!read_fire);
        read_req_valid = 0;
        repeat (24) @(negedge clk);
        if (!error_sticky || pending.size() != 0)
            $fatal(1, "QKV invalid address completion or sticky flag missing");

        read_rsp_ready = 0;
        read_req_valid = 1;
        read_req_payload = {2'b01, 5'(M-1), 6'(N-1)};
        do @(negedge clk); while (!read_fire);
        read_req_valid = 0;
        repeat (24) @(negedge clk);
        if (!read_rsp_valid)
            $fatal(1, "QKV reset exercise did not reach blocked response");
        rst=1;
        repeat (2) @(negedge clk);
        rst=0; read_rsp_ready=1;
        repeat (24) @(negedge clk);
        if (read_rsp_valid || error_sticky)
            $fatal(1, "QKV had stale control after reset");
        if (checked != JOBS*ENGINES*M*N + 1)
            $fatal(1, "QKV result coverage count mismatch");
        $display("PASS public QKV %0dx%0d K=%0d jobs=%0d results=%0d",
                 M,N,K,JOBS,checked);
        $finish;
    end

    initial begin
        #1500000;
        $fatal(1, "QKV watchdog expired");
    end
endmodule
