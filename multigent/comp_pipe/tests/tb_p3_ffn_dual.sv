`timescale 1ns/1ps

// Independent public-interface oracle for the two signed GEMM projections.
module tb_p3_ffn_dual;
    localparam int M = 32;
    localparam int N = 64;
    localparam int K = 64;
    localparam int TILE_LATENCY = K + M + N - 1;
    localparam int RESULTS_PER_JOB = 2*M*N;

    logic clk = 0;
    always #5 clk = ~clk;
    logic rst, cmd_valid, cmd_ready;
    logic [511:0] cmd_data;
    logic [1:0] cmd_opcode;
    logic cmd_engine, cmd_operand, cmd_bank, cmd_group;
    logic [5:0] cmd_addr, cmd_col;
    logic [4:0] cmd_row;
    logic [1:0] cmd_start_mask, cmd_clear_mask;
    logic [1:0] cmd_start_bank_a_mask, cmd_start_bank_b_mask;
    logic rsp_valid, rsp_ready, error_flag;
    logic [63:0] rsp_data;
    logic [1:0] busy_mask, done_pulse_mask;

    b0001_03_gated_ffn_top dut (.*);

    typedef struct packed {
        logic engine;
        logic [4:0] row;
        logic [5:0] col;
        logic signed [63:0] value;
    } expected_t;
    expected_t pending[$];

    int cycle, job, checked, canceled, response_stalls, command_stalls, load_count;
    logic [1:0] retain_first_job;
    bit fire, held_valid, stall_sink, hold_sink;
    logic [63:0] held_data;

    function automatic shortint a_input(input int epoch, row, k);
        if (k == 0)
            return shortint'(-32768 + epoch*67 + row*5);
        if (k == K-1)
            return shortint'(32610 - epoch*31 - row*13);
        return shortint'(((row*31 + k*51 + epoch*37) % 241) - 120);
    endfunction

    function automatic shortint b_input(input int epoch, engine, k, col);
        if (k == 0)
            return shortint'(32689 - col*11 - engine*41 - epoch*13);
        if (k == K-1)
            return shortint'(-32509 + col*13 + engine*59 + epoch*19);
        return shortint'(((col*29 + engine*53 + k*17 + epoch*23) % 223) - 111);
    endfunction

    function automatic longint signed dot(input int epoch, engine, row, col);
        longint signed total = 0;
        for (int k = 0; k < K; k++)
            total += longint'(a_input(epoch,row,k)) * longint'(b_input(epoch,engine,k,col));
        return total;
    endfunction

    function automatic expected_t expected_result();
        expected_t item;
        item.engine = cmd_engine;
        item.row = cmd_row;
        item.col = cmd_col;
        item.value = dot(job, int'(item.engine), int'(item.row), int'(item.col));
        if (retain_first_job[item.engine])
            item.value += dot(1, int'(item.engine), int'(item.row), int'(item.col));
        return item;
    endfunction

    always @(negedge clk)
        rsp_ready <= !hold_sink && (!stall_sink || cycle % 43 >= 13);

    always @(posedge clk) begin
        expected_t item;
        cycle++;
        fire = !rst && cmd_valid && cmd_ready;
        if (rst) begin
            canceled += pending.size();
            pending.delete();
            held_valid = 0;
        end else begin
            if (held_valid && (!rsp_valid || rsp_data !== held_data))
                $fatal(1, "FFN response changed while stalled");
            if (rsp_valid && rsp_ready) begin
                if (pending.size() != 1)
                    $fatal(1, "FFN unsolicited or duplicated response");
                item = pending.pop_front();
                if ($signed(rsp_data) !== item.value)
                    $fatal(1, "FFN mismatch job=%0d engine=%0d row=%0d col=%0d got=%0d expected=%0d",
                           job, item.engine, item.row, item.col, $signed(rsp_data), item.value);
                checked++;
            end
            held_valid = rsp_valid && !rsp_ready;
            held_data = rsp_data;
            if (held_valid)
                response_stalls++;
            if (cmd_valid && cmd_opcode == 2'b10 && !cmd_ready)
                command_stalls++;
            if (fire && cmd_opcode == 2'b10) begin
                if (pending.size() != 0)
                    $fatal(1, "FFN accepted a read without a free response slot");
                pending.push_back(expected_result());
            end
            if (fire && cmd_opcode == 2'b00)
                load_count++;
        end
    end

    task automatic send_cmd(input logic [1:0] opcode);
        cmd_opcode = opcode;
        cmd_valid = 1;
        do @(negedge clk); while (!fire);
        cmd_valid = 0;
    endtask

    task automatic load_word(input int engine, operand, group, k,
                             input logic [511:0] data);
        cmd_engine = 1'(engine);
        cmd_operand = 1'(operand);
        cmd_bank = 0;
        cmd_group = 1'(group);
        cmd_addr = 6'(k);
        cmd_data = data;
        send_cmd(2'b00);
    endtask

    task automatic load_all(input int epoch);
        logic [511:0] beat;
        int k;
        // Address zero is loaded last. The last write to engine 1 must really
        // be committed when a start command arrives on the very next edge.
        for (int step = 1; step <= K; step++) begin
            k = step % K;
            beat = '0;
            for (int row = 0; row < M; row++)
                beat[16*row +: 16] = a_input(epoch,row,k);
            load_word(0,0,0,k,beat);
            load_word(1,0,0,k,beat);
            for (int e = 0; e < 2; e++) begin
                for (int group = 0; group < 2; group++) begin
                    for (int lane = 0; lane < 32; lane++)
                        beat[16*lane +: 16] = b_input(epoch,e,k,group*32+lane);
                    load_word(e,1,group,k,beat);
                end
            end
        end
    endtask

    task automatic start_job(input logic [1:0] engines, clears);
        cmd_start_mask = engines;
        cmd_clear_mask = clears;
        send_cmd(2'b01);
        if (busy_mask !== engines)
            $fatal(1, "FFN engine mask not launched concurrently, got=%b expected=%b", busy_mask, engines);
    endtask

    task automatic wait_job(input logic [1:0] engines);
        int launched;
        launched = cycle;
        while (cycle-launched < TILE_LATENCY && done_pulse_mask == 0) begin
            if (busy_mask !== engines)
                $fatal(1, "FFN engine stopped before completion");
            @(negedge clk);
        end
        if (busy_mask !== 2'b00 || done_pulse_mask !== engines || cycle-launched != TILE_LATENCY)
            $fatal(1, "FFN invalid compute duration or completion mask, duration=%0d busy=%b done=%b",
                   cycle-launched, busy_mask, done_pulse_mask);
    endtask

    task automatic read_coord(input int engine, row, col);
        cmd_engine = 1'(engine);
        cmd_row = 5'(row);
        cmd_col = 6'(col);
        send_cmd(2'b10);
    endtask

    task automatic read_all;
        int checked_before;
        int row;
        checked_before = checked;
        stall_sink = 1;
        for (int index = 0; index < M*N; index++) begin
            for (int engine = 0; engine < 2; engine++) begin
                row = (index/N + 7*engine) % M;
                read_coord(engine, row, (17*(index%N) + row + 9*engine) % N);
            end
        end
        stall_sink = 0;
        repeat (20) @(negedge clk);
        if (pending.size() || checked-checked_before != RESULTS_PER_JOB || rsp_valid)
            $fatal(1, "FFN full-tile reads did not drain exactly once");
        if (error_flag)
            $fatal(1, "FFN asserted an error on valid traffic");
    endtask

    initial begin
        rst=1; cmd_valid=0; cmd_data='0; cmd_opcode='0; cmd_engine=0;
        cmd_operand=0; cmd_bank=0; cmd_group=0; cmd_addr='0;
        cmd_row='0; cmd_col='0; cmd_start_mask='0; cmd_clear_mask='0;
        cmd_start_bank_a_mask='0; cmd_start_bank_b_mask='0;
        hold_sink=0; stall_sink=0; retain_first_job='0;
        repeat (3) @(negedge clk);
        rst=0;

        job=1;
        load_all(job);
        start_job(2'b11,2'b11);
        wait_job(2'b11);
        read_all();

        job=2;
        retain_first_job=2'b01;
        load_all(job);
        start_job(2'b11,2'b10);
        wait_job(2'b11);
        read_all();

        // One engine can launch while an already accepted result is stalled.
        // Reset both the in-flight compute wave and the blocked scalar result.
        hold_sink=1;
        read_coord(1,31,63);
        repeat (12) @(negedge clk);
        if (!rsp_valid || pending.size() != 1)
            $fatal(1, "FFN reset test never reached held response");
        start_job(2'b01,2'b01);
        repeat (37) @(negedge clk);
        if (busy_mask !== 2'b01 || !rsp_valid)
            $fatal(1, "FFN reset test did not overlap compute and parked response");
        rst=1;
        repeat (2) @(negedge clk);
        rst=0;
        hold_sink=0;
        cmd_opcode=2'b10;
        #1;
        if (busy_mask || done_pulse_mask || rsp_valid || error_flag || cmd_ready)
            $fatal(1, "FFN stale state or readable result after reset");

        // Reuse both resident operand memories immediately. A no-clear start
        // must accumulate only the new wave because reset cleared PE state.
        retain_first_job=0;
        @(negedge clk);
        start_job(2'b11,2'b00);
        wait_job(2'b11);
        read_all();

        if (checked != 3*RESULTS_PER_JOB || canceled != 1 || load_count != 12*K ||
            response_stalls == 0 || command_stalls == 0)
            $fatal(1, "FFN coverage count mismatch");
        $display("PASS FFN two concurrent 32x64 K=64 engines, exact results=%0d, loads=%0d, response stall cycles=%0d, request stall cycles=%0d, reset drops=%0d, launch-to-done=%0d",
                 checked, load_count, response_stalls, command_stalls, canceled, TILE_LATENCY);
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "FFN watchdog expired");
    end
endmodule
