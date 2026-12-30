module tb_p2_two_tower;
    localparam int ENGINES = 2;
    localparam int ROWS = 128;
    localparam int K = 1024;
    localparam int K_WORDS = K/16;

    bit clk = 0;
    always #5 clk = !clk;
    bit rst = 1;

    bit load_valid, load_engine_id, load_operand_sel;
    bit [6:0] load_group_index;
    bit [5:0] load_addr_word;
    bit [511:0] load_payload;
    wire load_ready;
    bit start_valid, start_bank_select;
    bit [1:0] start_mask, start_sum_clear;
    wire [4:0] start_payload = {start_bank_select,start_sum_clear,start_mask};
    wire start_ready;
    bit read_req_valid, read_rsp_ready;
    bit [7:0] read_req_payload;
    wire read_engine_id = read_req_payload[7];
    wire [6:0] read_row_index = read_req_payload[6:0];
    wire read_req_ready, read_rsp_valid, error_sticky, rsp_error, rsp_engine_id;
    wire [6:0] rsp_row_index;
    wire [63:0] read_rsp_payload;
    wire [1:0] busy_mask, done_mask;
    two_tower_top dut (.*);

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
        load_group_index = 7'(row);
        load_addr_word = 6'(addr);
        load_payload = payload;
        @(posedge clk);
        if (!(load_ready) || (|busy_mask))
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
        start_valid = 1;
        start_mask = '1; start_sum_clear = {2{clear}};
        @(posedge clk);
        if (!start_ready)
            $fatal(1, "legal start refused");
        @(negedge clk);
        start_valid = 0;
    endtask

    task automatic finish_job;
        bit all_busy_seen;
        for (int n = 0; n < K_WORDS+24; n++) begin
            @(posedge clk);
            if (&busy_mask)
                all_busy_seen = 1;
            if (all_busy_seen && (&done_mask)) begin
                if ((|busy_mask) || error_sticky)
                    $fatal(1, "invalid compute lifecycle busy=%b error=%b", busy_mask, error_sticky);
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
        read_rsp_ready = 0;
        @(posedge clk);
        if (!read_req_ready)
            $fatal(1, "legal result request refused");
        @(negedge clk);
        read_req_valid = 0;
        for (int i = 0; i < 16; i++) begin
            @(posedge clk);
            if (read_rsp_valid) begin
                got = 1;
                held = read_rsp_payload;
                if (error_sticky || rsp_error || rsp_engine_id != 1'(engine) || rsp_row_index != 7'(row) || held !== 64'(expected))
                    $fatal(1, "engine=%0d row=%0d expected=%0d got=0x%h",
                           engine, row, expected, held);
                break;
            end
        end
        if (!got)
            $fatal(1, "read timeout");
        repeat ((row+engine) % 3) begin
            @(posedge clk);
            if (!read_rsp_valid || read_rsp_payload !== held || error_sticky || rsp_error || rsp_engine_id != 1'(engine) || rsp_row_index != 7'(row))
                $fatal(1, "result changed while receiver stalled");
        end
        @(negedge clk);
        read_rsp_ready = 1;
        @(posedge clk);
        if (!read_rsp_valid || read_rsp_payload !== held)
            $fatal(1, "stalled result lost before transfer");
        checked_rows++;
        @(negedge clk);
        read_rsp_ready = 0;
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
        if (!(&busy_mask))
            $fatal(1, "expected all engines active before mid-flight reset");
        reset_now();
        if (done_mask != '0 || busy_mask != '0)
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

        start_all(0);
        finish_job();
        for (int e = 0; e < ENGINES; e++)
            for (int row = 0; row < ROWS; row++)
                read_row(e, row, 2*exact_result(e,row,1));

        if (checked_rows != 3*ENGINES*ROWS || loaded_words != ENGINES*K_WORDS*(ROWS+2))
            $fatal(1, "insufficient readback or initialization coverage");
        $display("PASS two_tower checked_rows=%0d loaded_words=%0d compute_cycles_max=%0d",
                 checked_rows, loaded_words, elapsed_compute_cycles);
        $finish;
    end
endmodule
