module tb_attention_staged_readout;
    bit clk = 0;
    always #5 clk = ~clk;

    logic rst, load_ctrl_valid, load_data_valid, start_valid, result_req_valid, result_rsp_ready;
    logic load_ctrl_ready, load_data_ready, start_ready, result_req_ready, result_rsp_valid;
    logic [19:0] load_ctrl_payload;
    logic [511:0] load_data_payload;
    logic [11:0] start_payload, result_req_payload;
    logic [63:0] result_rsp_payload;
    logic [1:0] engine_busy, engine_done, sticky_error;

    b0001_02_attention_top #(.NUM_ENGINES(2)) dut (.*);

    function automatic int a_word(input int engine, row, k, input bit reload);
        return (row + engine + 1) * ((k % 5) - 2 + (reload && k == 0 ? 5 : 0));
    endfunction

    function automatic int b_word(input int engine, k, col);
        return (col - 17 + engine) * ((k % 3) + 1);
    endfunction

    function automatic logic signed [63:0] expected_score(
        input int engine, row, col, input bit reload
    );
        logic signed [63:0] sum;
        sum = '0;
        for (int k = 0; k < 64; k++)
            sum += 64'(a_word(engine, row, k, reload)) * 64'(b_word(engine, k, col));
        return sum;
    endfunction

    task automatic load_operand(input int engine, input bit load_b, input int k, input bit reload);
        @(negedge clk);
        load_ctrl_valid = 1;
        load_data_valid = 1;
        load_ctrl_payload = {2'(engine), load_b, 1'b0, 10'd0, 6'(k)};
        for (int lane = 0; lane < 32; lane++)
            load_data_payload[16*lane +: 16] =
                load_b ? 16'(b_word(engine, k, lane)) : 16'(a_word(engine, lane, k, reload));
        do @(posedge clk); while (!(load_ctrl_ready && load_data_ready));
    endtask

    task automatic expect_staged_response(input logic signed [63:0] expected);
        // Called at the falling edge following acceptance. The response
        // becomes visible four rising edges after the request edge.
        repeat (4) begin
            if (result_rsp_valid || result_req_ready)
                $fatal(1, "attention published early or released the pending slot");
            @(negedge clk);
        end
        if (!result_rsp_valid || $signed(result_rsp_payload) !== expected)
            $fatal(1, "attention staged response got=%0d valid=%b want=%0d",
                   $signed(result_rsp_payload), result_rsp_valid, expected);
    endtask

    task automatic wait_for_done(input logic [1:0] mask);
        do @(negedge clk); while ((engine_done & mask) != mask);
    endtask

    initial begin
        rst = 1;
        result_rsp_ready = 0;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 0;
        for (int engine = 0; engine < 2; engine++)
            for (int k = 0; k < 64; k++) begin
                load_operand(engine, 0, k, 0);
                load_operand(engine, 1, k, 0);
            end

        @(negedge clk);
        load_ctrl_valid = 0;
        load_data_valid = 0;
        start_payload = 12'h033;
        start_valid = 1;
        do @(posedge clk); while (!start_ready);
        @(negedge clk);
        start_valid = 0;
        wait_for_done(2'b11);

        load_operand(0, 0, 0, 1);
        @(negedge clk);
        load_ctrl_valid = 0;
        load_data_valid = 0;
        @(negedge clk);
        result_req_payload = {2'd0, 5'd0, 5'd0};
        result_req_valid = 1;
        start_payload = 12'h011;
        start_valid = 1;
        @(posedge clk);
        if (!start_ready || !result_req_ready)
            $fatal(1, "attention did not accept a pending result and its next start together");
        @(negedge clk);
        start_valid = 0;
        result_req_payload = {2'd1, 5'd31, 5'd28};
        expect_staged_response(expected_score(0, 0, 0, 0));
        do begin
            if (result_req_ready || !result_rsp_valid ||
                $signed(result_rsp_payload) !== expected_score(0, 0, 0, 0))
                $fatal(1, "attention failed to hold the old response across the next job");
            @(negedge clk);
        end while (!engine_done[0]);
        if (!result_rsp_valid || $signed(result_rsp_payload) !== expected_score(0, 0, 0, 0))
            $fatal(1, "attention overwrote the old response at completion of the next job");

        result_rsp_ready = 1;
        @(posedge clk);
        if (result_req_ready) $fatal(1, "attention admitted a second outstanding request");
        @(posedge clk);
        if (!result_req_ready) $fatal(1, "attention did not reopen the slot after retirement");
        @(negedge clk);
        result_req_valid = 0;
        result_rsp_ready = 0;
        expect_staged_response(expected_score(1, 31, 28, 0));
        result_rsp_ready = 1;
        @(posedge clk);

        @(negedge clk);
        result_req_payload = {2'd0, 5'd0, 5'd0};
        result_req_valid = 1;
        result_rsp_ready = 0;
        @(posedge clk);
        if (!result_req_ready) $fatal(1, "attention did not accept the new job's result request");
        @(negedge clk);
        result_req_valid = 0;
        expect_staged_response(expected_score(0, 0, 0, 1));
        result_rsp_ready = 1;
        @(posedge clk);

        @(negedge clk);
        if (sticky_error != '0) $fatal(1, "attention legal commands raised sticky_error");
        result_req_payload = {2'd1, 5'd14, 5'd15};
        result_req_valid = 1;
        result_rsp_ready = 0;
        @(posedge clk);
        if (!result_req_ready) $fatal(1, "attention did not accept the request preceding reset");
        @(negedge clk);
        result_req_valid = 0;
        rst = 1;
        @(negedge clk);
        rst = 0;
        repeat (8) begin
            if (result_rsp_valid || result_req_ready || engine_done != '0 || engine_busy != '0)
                $fatal(1, "attention reset failed to invalidate in-flight read or job state");
            @(negedge clk);
        end
        $display("PASS attention staged readout latency, hold, old-job snapshot, serialization and reset");
        $finish;
    end

    initial begin
        #40000;
        $fatal(1, "attention staged readout timeout busy=%b done=%b", engine_busy, engine_done);
    end
endmodule
