module tb_lstm;
    localparam int ENGINES = 4;
    localparam int ROWS = 64;
    localparam int K = 1024;
    localparam int K_WORDS = K/16;

    bit clk = 0;
    always #5 clk = !clk;
    bit rst = 1;

    bit load_ctrl_valid, load_data_valid;
    bit [15:0] load_ctrl_payload;
    bit [511:0] load_data_payload;
    wire load_ctrl_ready, load_data_ready;
    bit start_cmd_valid;
    bit [4:0] start_cmd_payload;
    wire start_cmd_ready;
    bit result_req_valid, result_resp_ready;
    bit [7:0] result_req_payload;
    wire result_req_ready, result_resp_valid, resp_error;
    wire signed [63:0] result_resp_payload;
    wire [3:0] engine_busy, engine_done;
    b0002_07_lstm_top dut (.*);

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
        load_ctrl_valid = 1;
        load_data_valid = 1;
        load_ctrl_payload = {7'(addr), 6'(row), weight_sel, 2'(engine)};
        load_data_payload = payload;
        @(posedge clk);
        if (!(load_ctrl_ready && load_data_ready) || (|engine_busy))
            $fatal(1, "legal idle load refused engine=%0d row=%0d addr=%0d", engine, row, addr);
        loaded_words++;
        @(negedge clk);
        load_ctrl_valid = 0;
        load_data_valid = 0;
    endtask

    task automatic load_vectors(input int phase);
        for (int e = 0; e < ENGINES; e++)
            for (int addr = 0; addr < K_WORDS; addr++)
                load_one(e, 0, 0, addr, phase);
    endtask

    task automatic start_all(input bit clear);
        @(negedge clk);
        start_cmd_valid = 1;
        start_cmd_payload = {clear, 4'hf};
        @(posedge clk);
        if (!start_cmd_ready)
            $fatal(1, "legal start refused");
        @(negedge clk);
        start_cmd_valid = 0;
    endtask

    task automatic finish_job;
        bit all_busy_seen;
        for (int n = 0; n < K_WORDS+24; n++) begin
            @(posedge clk);
            if (&engine_busy)
                all_busy_seen = 1;
            if (all_busy_seen && (&engine_done)) begin
                if ((|engine_busy) || resp_error)
                    $fatal(1, "invalid compute lifecycle busy=%b error=%b", engine_busy, resp_error);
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
        result_req_valid = 1;
        result_req_payload = {6'(row), 2'(engine)};
        result_resp_ready = 0;
        @(posedge clk);
        if (!result_req_ready)
            $fatal(1, "legal result request refused");
        @(negedge clk);
        result_req_valid = 0;
        for (int i = 0; i < 16; i++) begin
            @(posedge clk);
            if (result_resp_valid) begin
                got = 1;
                held = result_resp_payload;
                if (resp_error || !($signed(held) == expected))
                    $fatal(1, "engine=%0d row=%0d expected=%0d got=0x%h",
                           engine, row, expected, held);
                break;
            end
        end
        if (!got)
            $fatal(1, "read timeout");
        repeat ((row+engine) % 3) begin
            @(posedge clk);
            if (!result_resp_valid || result_resp_payload !== held || resp_error)
                $fatal(1, "result changed while receiver stalled");
        end
        @(negedge clk);
        result_resp_ready = 1;
        @(posedge clk);
        if (!result_resp_valid || result_resp_payload !== held)
            $fatal(1, "stalled result lost before transfer");
        checked_rows++;
        @(negedge clk);
        result_resp_ready = 0;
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
        if (!(&engine_busy))
            $fatal(1, "expected all engines active before mid-flight reset");
        reset_now();
        if (engine_done != '0 || engine_busy != '0)
            $fatal(1, "reset left stale lifecycle state");

        start_all(1);
        finish_job();
        for (int e = 0; e < ENGINES; e++)
            for (int row = 0; row < ROWS; row++)
                read_row(e, row, exact_result(e, row, 0));

        load_vectors(1);
        start_all(0);
        finish_job();
        for (int e = 0; e < ENGINES; e++) begin
            for (int row = 0; row < ROWS; row++) begin
                expected = exact_result(e, row, 1) + exact_result(e, row, 0);
                read_row(e, row, expected);
            end
        end

        if (checked_rows != 2*ENGINES*ROWS || loaded_words != ENGINES*K_WORDS*(ROWS+2))
            $fatal(1, "insufficient readback or initialization coverage");
        $display("PASS lstm checked_rows=%0d loaded_words=%0d compute_cycles_max=%0d",
                 checked_rows, loaded_words, elapsed_compute_cycles);
        $finish;
    end
endmodule
