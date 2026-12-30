module tb_attention_local_control #(
    parameter int MAC_PIPE_STAGES = 1
);
    localparam int ROWS = 9;
    localparam int COLS = 5;
    localparam int DEPTH = 8;
    localparam int RUN_CYCLES = DEPTH + ROWS + COLS + MAC_PIPE_STAGES;

    bit clk = 0;
    always #5 clk = ~clk;

    logic rst;
    logic load_valid, load_ready, load_operand_sel, load_bank_sel;
    logic [4:0] load_group_idx;
    logic [$clog2(DEPTH)-1:0] load_k_addr;
    logic [511:0] load_data;
    logic start_pulse, sum_clear, compute_bank_sel;
    logic result_req_valid, result_req_ready, result_rsp_valid, result_rsp_ready;
    logic [4:0] result_req_row, result_req_col;
    logic [63:0] result_rsp_data;
    logic busy, done, error;

    attention_score_engine #(
        .TILE_M(ROWS), .TILE_N(COLS), .TILE_K(DEPTH),
        .MAC_PIPE_STAGES(MAC_PIPE_STAGES)
    ) dut (.*);

    bit expected_busy, expected_done, expected_error, expected_job_clear;
    int expected_phase;

    // The reference derives control from accepted starts and elapsed clock
    // edges. It does not read the DUT's counter or controller state.
    always @(posedge clk) begin
        if (rst) begin
            expected_busy <= 0;
            expected_done <= 0;
            expected_error <= 0;
            expected_job_clear <= 0;
            expected_phase <= 0;
        end else begin
            if ({busy, done, error} !== {expected_busy, expected_done, expected_error})
                $fatal(1, "job control mismatch at phase %0d", expected_phase);

            if (start_pulse && (expected_busy || compute_bank_sel))
                expected_error <= 1;

            if (start_pulse && !expected_busy && !compute_bank_sel) begin
                expected_busy <= 1;
                expected_done <= 0;
                expected_job_clear <= sum_clear;
                expected_phase <= 0;
            end else if (expected_busy) begin
                if (expected_phase == RUN_CYCLES - 1) begin
                    expected_busy <= 0;
                    expected_done <= 1;
                end else begin
                    expected_phase <= expected_phase + 1;
                end
            end
        end
    end

    for (genvar r = 0; r < ROWS; r++) begin : check_row
        for (genvar c = 0; c < COLS; c++) begin : check_col
            always @(posedge clk) begin
                if (!rst) begin
                    if (dut.gen_row[r].gen_col[c].u_pe.step_valid !== expected_busy)
                        $fatal(1, "PE[%0d][%0d] step mismatch at phase %0d", r, c, expected_phase);
                    if (dut.gen_row[r].gen_col[c].u_pe.clear !==
                        (expected_busy && expected_job_clear && expected_phase == r + c))
                        $fatal(1, "PE[%0d][%0d] clear mismatch at phase %0d", r, c, expected_phase);
                end
            end
        end
    end

    function automatic int a_word(input int lane, k);
        return (lane + 2) * (k - 3);
    endfunction

    function automatic int b_word(input int lane, k);
        return (lane - 3) * (k + 1);
    endfunction

    task automatic load_word(input bit operand, input int k);
        @(negedge clk);
        load_valid = 1;
        load_operand_sel = operand;
        load_k_addr = $clog2(DEPTH)'(k);
        for (int lane = 0; lane < 32; lane++)
            load_data[16*lane +: 16] = 16'(operand ? b_word(lane, k) : a_word(lane, k));
        @(posedge clk);
        if (!load_ready) $fatal(1, "idle load was rejected");
    endtask

    task automatic launch(input bit clear_job, input bit bank);
        @(negedge clk);
        start_pulse = 1;
        sum_clear = clear_job;
        compute_bank_sel = bank;
        @(negedge clk);
        start_pulse = 0;
    endtask

    task automatic check_score(input int row, col, copies);
        logic signed [63:0] wanted;
        wanted = '0;
        for (int k = 0; k < DEPTH; k++)
            wanted += 64'(a_word(row, k)) * 64'(b_word(col, k)) * 64'(copies);

        @(negedge clk);
        result_req_row = 5'(row);
        result_req_col = 5'(col);
        result_req_valid = 1;
        do @(posedge clk); while (!result_req_ready);
        @(negedge clk);
        result_req_valid = 0;
        while (!result_rsp_valid) @(negedge clk);
        if ($signed(result_rsp_data) !== wanted)
            $fatal(1, "score [%0d][%0d] got %0d expected %0d", row, col, $signed(result_rsp_data), wanted);
        @(posedge clk);
    endtask

    task automatic check_job(input int copies);
        while (!done) @(negedge clk);
        for (int row = 0; row < ROWS; row++)
            for (int col = 0; col < COLS; col++)
                check_score(row, col, copies);
    endtask

    initial begin
        rst = 1;
        load_valid = 0;
        load_operand_sel = 0;
        load_bank_sel = 0;
        load_group_idx = 0;
        load_k_addr = 0;
        load_data = 0;
        start_pulse = 0;
        sum_clear = 0;
        compute_bank_sel = 0;
        result_req_valid = 0;
        result_req_row = 0;
        result_req_col = 0;
        result_rsp_ready = 1;

        repeat (2) @(negedge clk);
        rst = 0;
        for (int k = 0; k < DEPTH; k++) begin
            load_word(0, k);
            load_word(1, k);
        end
        @(negedge clk);
        load_valid = 0;

        launch(1, 1); // Invalid compute bank must never seed local control.
        launch(1, 0);
        launch(0, 0); // A start while busy must not interrupt the old job.
        while (expected_phase != RUN_CYCLES - 1) @(negedge clk);
        start_pulse = 1; // The final busy edge still rejects the new start.
        sum_clear = 1;
        @(negedge clk);
        start_pulse = 0;
        check_job(1);

        launch(0, 0);
        check_job(2);

        launch(1, 0);
        repeat (3) @(negedge clk);
        rst = 1;
        @(negedge clk);
        rst = 0;

        // The next job starts from reset accumulators and resident operands.
        // Clear is disabled so a stuck clear token cannot hide behind reset.
        launch(0, 0);
        check_job(1);
        $display("PASS attention local control MAC_PIPE_STAGES=%0d, 135 checked scores", MAC_PIPE_STAGES);
        $finish;
    end

    initial begin
        #50000;
        $fatal(1, "attention local control test timed out");
    end
endmodule
