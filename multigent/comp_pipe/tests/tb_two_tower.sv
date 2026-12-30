module tb_two_tower;
    localparam int ENGINES = 2;
    localparam int ROWS = 128;
    localparam int K = 512;
    localparam int K_WORDS = K/16;

    bit clk = 0;
    always #5 clk = !clk;
    bit rst = 1;

    bit load_valid, load_engine_id, load_operand_sel;
    bit [6:0] load_group_idx;
    bit [4:0] load_addr;
    bit [511:0] load_data;
    wire load_ready;
    bit cmd_valid;
    bit [1:0] cmd_payload;
    wire cmd_ready;
    bit read_req_valid, resp_ready;
    bit [7:0] read_req_payload;
    wire read_req_ready, resp_valid, error_sticky;
    wire [63:0] resp_payload;
    wire [1:0] busy_vec, done_vec;
    b0001_09_two_tower_top dut (.*);

    int loaded_words, checked_rows;
    int elapsed_compute_cycles;

    function automatic bit signed [15:0] weight(input int engine, input int row, input int k);
        if (k == 0)
            return 16'(3*(engine+1)*(row+1));
        if (k == K-1)
            return ((row+engine) % 2 == 0) ? -16'sd32768 : 16'(row+23);
        if (k % 16 == (row % 16))
            return 16'(((engine+1)*31 + row*19 + k*3) % 127 - 63);
        return 16'sd0;
    endfunction

    function automatic bit signed [15:0] vector_word(input int engine, input int phase, input int k);
        if (k == K-1)
            return phase == 0 ? -16'sd32768 : 16'sd32767;
        return 16'((engine*17 + phase*113 + k*37) % 251 - 125);
    endfunction

    function automatic longint signed exact_result(input int engine, input int row, input int phase);
        longint signed expected;
        expected = 0;
        for (int k = 0; k < K; k++)
            expected += longint'(weight(engine, row, k)) * longint'(vector_word(engine, phase, k));
        return expected;
    endfunction

    task automatic reset_now;
        @(negedge clk);
        rst = 1;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 0;
    endtask

    task automatic load_one(input int engine, input bit weight_sel, input int row,
                            input int addr, input int phase);
        bit [511:0] payload;
        payload = {16{32'hfa5efeed}};
        for (int lane = 0; lane < 16; lane++)
            payload[16*lane +: 16] = weight_sel ? weight(engine, row, addr*16+lane)
                                              : vector_word(engine, phase, addr*16+lane);
        @(negedge clk);
        load_valid = 1;
        load_engine_id = 1'(engine);
        load_operand_sel = weight_sel;
        load_group_idx = 7'(row);
        load_addr = 5'(addr);
        load_data = payload;
        @(posedge clk);
        if (!(load_ready) || (|busy_vec))
            $fatal(1, "legal idle load refused engine=%0d row=%0d addr=%0d", engine, row, addr);
        loaded_words++;
        @(negedge clk);
        load_valid = 0;
    endtask

    task automatic load_vectors(input int phase);
        for (int e = 0; e < ENGINES; e++)
            for (int addr = 0; addr < K_WORDS; addr++)
                load_one(e, 0, 0, addr, phase);
    endtask

    task automatic start_all(input bit clear);
        @(negedge clk);
        cmd_valid = 1;
        cmd_payload = '1;
        @(posedge clk);
        if (!cmd_ready)
            $fatal(1, "legal start refused");
        @(negedge clk);
        cmd_valid = 0;
    endtask

    task automatic finish_job;
        bit all_busy_seen;
        for (int n = 0; n < K_WORDS+24; n++) begin
            @(posedge clk);
            if (&busy_vec)
                all_busy_seen = 1;
            if (all_busy_seen && (&done_vec)) begin
                if ((|busy_vec) || error_sticky)
                    $fatal(1, "invalid compute lifecycle busy=%b error=%b", busy_vec, error_sticky);
                if (n > elapsed_compute_cycles)
                    elapsed_compute_cycles = n;
                return;
            end
        end
        $fatal(1, "elapsed compute exceeded conservative bound");
    endtask

    task automatic read_row(input int engine, input int row, input longint signed expected);
        bit got;
        bit [63:0] held;
        @(negedge clk);
        read_req_valid = 1;
        read_req_payload = {1'(engine), 7'(row)};
        resp_ready = 0;
        @(posedge clk);
        if (!read_req_ready)
            $fatal(1, "legal result request refused");
        @(negedge clk);
        read_req_valid = 0;
        for (int i = 0; i < 16; i++) begin
            @(posedge clk);
            if (resp_valid) begin
                got = 1;
                held = resp_payload;
                if (error_sticky || !(held == {8'b0, 1'(engine), 7'(row), 48'(expected)}))
                    $fatal(1, "engine=%0d row=%0d expected=%0d got=0x%h",
                           engine, row, expected, held);
                break;
            end
        end
        if (!got)
            $fatal(1, "read timeout");
        repeat ((row+engine) % 3) begin
            @(posedge clk);
            if (!resp_valid || resp_payload !== held || error_sticky)
                $fatal(1, "result changed while receiver stalled");
        end
        @(negedge clk);
        resp_ready = 1;
        @(posedge clk);
        if (!resp_valid || resp_payload !== held)
            $fatal(1, "stalled result lost before transfer");
        checked_rows++;
        @(negedge clk);
        resp_ready = 0;
    endtask

    initial begin
        longint signed expected;
        reset_now();
        load_vectors(0);
        for (int e = 0; e < ENGINES; e++)
            for (int row = 0; row < ROWS; row++)
                for (int addr = 0; addr < K_WORDS; addr++)
                    load_one(e, 1, row, addr, 0);
        start_all(1);
        repeat (5) @(posedge clk);
        if (!(&busy_vec))
            $fatal(1, "expected all engines active before mid-flight reset");
        reset_now();
        if (done_vec != '0 || busy_vec != '0)
            $fatal(1, "reset left stale lifecycle state");

        start_all(1);
        finish_job();
        for (int e = 0; e < ENGINES; e++)
            for (int row = 0; row < ROWS; row++)
                read_row(e, row, exact_result(e, row, 0));

        load_vectors(1);
        start_all(1);
        finish_job();
        for (int e = 0; e < ENGINES; e++) begin
            for (int row = 0; row < ROWS; row++) begin
                expected = exact_result(e, row, 1);
                read_row(e, row, expected);
            end
        end

        if (checked_rows != 2*ENGINES*ROWS || loaded_words != ENGINES*K_WORDS*(ROWS+2))
            $fatal(1, "insufficient readback or initialization coverage");
        $display("PASS two_tower checked_rows=%0d loaded_words=%0d compute_cycles_max=%0d",
                 checked_rows, loaded_words, elapsed_compute_cycles);
        $finish;
    end
endmodule
