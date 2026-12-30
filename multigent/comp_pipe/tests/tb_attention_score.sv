module tb_attention_score;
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

    function automatic integer a_value(input int e,r,k);
        return ((13*e + 3*r + k) % 23) - 11;
    endfunction

    function automatic integer b_value(input int e,k,c);
        return ((7*e + 5*k + 3*c) % 29) - 14;
    endfunction

    task automatic load(input int e, bit b, input int k);
        @(negedge clk);
        load_ctrl_valid = 1;
        load_data_valid = 1;
        load_ctrl_payload = {2'(e),b,1'b0,5'd0,5'd0,6'(k)};
        for (int i=0; i<32; i++)
            load_data_payload[16*i+:16] = b ? 16'(b_value(e,k,i)) : 16'(a_value(e,i,k));
        do @(posedge clk); while (!(load_ctrl_ready && load_data_ready));
    endtask

    task automatic read_score(input int e,r,c);
        logic signed [63:0] expected_value, held;
        expected_value = 0;
        for (int k=0; k<64; k++)
            expected_value += 64'(a_value(e,r,k)*b_value(e,k,c));
        @(negedge clk);
        result_req_valid = 1;
        result_req_payload = {2'(e),5'(r),5'(c)};
        result_rsp_ready = 0;
        do @(posedge clk); while (!result_req_ready);
        @(negedge clk);
        result_req_valid = 0;
        do @(posedge clk); while (!result_rsp_valid);
        held = $signed(result_rsp_payload);
        if (held !== expected_value)
            $fatal(1,"attention e=%0d row=%0d col=%0d got=%0d want=%0d",e,r,c,held,expected_value);
        repeat (2) begin
            @(posedge clk);
            if (!result_rsp_valid || $signed(result_rsp_payload) !== held)
                $fatal(1,"attention response changed under backpressure");
        end
        @(negedge clk);
        result_rsp_ready = 1;
        @(posedge clk);
    endtask

    initial begin
        rst = 1;
        repeat (3) @(posedge clk);
        @(negedge clk); rst = 0;
        for (int e=0; e<4; e++)
            for (int k=0; k<64; k++) begin
                load(e,0,k);
                load(e,1,k);
            end
        @(negedge clk);
        load_ctrl_valid = 0;
        load_data_valid = 0;
        start_payload = 12'h0ff;
        start_valid = 1;
        do @(posedge clk); while (!start_ready);
        @(negedge clk); start_valid = 0;
        do @(posedge clk); while (engine_done != 4'hf);
        for (int e=0; e<4; e++) begin
            read_score(e,0,0);
            read_score(e,16,21);
            read_score(e,31,31);
        end
        if (sticky_error != '0) $fatal(1,"attention legal commands raised sticky_error");
        $display("PASS attention score four concurrent head tiles, 12 checked results and stalls");
        $finish;
    end

    initial begin
        #50000;
        $fatal(1,"attention timeout load=%b/%b done=%b",load_ctrl_valid,load_ctrl_ready,engine_done);
    end
endmodule
