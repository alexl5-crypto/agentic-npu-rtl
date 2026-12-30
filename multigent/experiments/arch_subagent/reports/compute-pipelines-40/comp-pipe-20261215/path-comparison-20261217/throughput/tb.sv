module tb;
    bit clk = 0;
    always #5 clk = ~clk;
    logic rst, load_ctrl_valid, load_data_valid, start_valid, result_req_valid, result_rsp_ready;
    logic load_ctrl_ready, load_data_ready, start_ready, result_req_ready, result_rsp_valid;
    logic [19:0] load_ctrl_payload;
    logic [511:0] load_data_payload;
    logic [11:0] start_payload, result_req_payload;
    logic [63:0] result_rsp_payload;
    logic [3:0] engine_busy, engine_done, sticky_error;
    b0001_02_attention_top dut (.*);

    int load_first, load_last, launch, request_cycle, prior_request, responded;
    int read_row[4] = '{30, 30, 31, 31};
    int read_col[4] = '{30, 31, 30, 31};
    int requested;
    function automatic int now_cycle();
        return int'($time / 10);
    endfunction

    initial begin
        rst = 1;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 0;
        load_data_payload = {32{16'd1}};
        for (int e = 0; e < 4; e++) begin
            for (int ab = 0; ab < 2; ab++) begin
                for (int k = 0; k < 64; k++) begin
                    load_ctrl_valid = 1;
                    load_data_valid = 1;
                    load_ctrl_payload = {2'(e), 1'(ab), 1'b0, 5'd0, 5'd0, 6'(k)};
                    do @(posedge clk); while (!(load_ctrl_ready && load_data_ready));
                    if (e == 0 && ab == 0 && k == 0)
                        load_first = now_cycle();
                    load_last = now_cycle();
                    @(negedge clk);
                end
            end
        end
        load_ctrl_valid = 0;
        load_data_valid = 0;
        start_valid = 1;
        start_payload = 12'h0ff;
        do @(posedge clk); while (!start_ready);
        launch = now_cycle();
        @(negedge clk);
        start_valid = 0;
        while (engine_done != 4'hf)
            @(negedge clk);
        $display("load_beats=512 load_cycles=%0d start_after_last_load=%0d compute_cycles=%0d",
                 load_last - load_first + 1, launch - load_last, now_cycle() - 1 - launch);
        result_req_valid = 1;
        result_rsp_ready = 1;
        result_req_payload = {2'd0, 5'(read_row[0]), 5'(read_col[0])};
        while (responded < 4) begin
            @(posedge clk);
            if (result_req_valid && result_req_ready) begin
                prior_request = request_cycle;
                request_cycle = now_cycle();
                if (requested > 0)
                    $display("read_accept_interval=%0d", request_cycle - prior_request);
                requested++;
            end
            if (result_rsp_valid && result_rsp_ready) begin
                $display("read [%0d,%0d]=%0d expected=64 response_retire_after_accept=%0d",
                         read_row[responded], read_col[responded],
                         result_rsp_payload, now_cycle() - request_cycle);
                responded++;
            end
            @(negedge clk);
            result_req_valid = requested < 4;
            if (result_req_valid)
                result_req_payload = {2'd0, 5'(read_row[requested]), 5'(read_col[requested])};
        end
        if (sticky_error != 0) $fatal(1, "legal command caused error");
        $finish;
    end
    initial begin
        #30000;
        $fatal(1, "timed out");
    end
endmodule
