module tb_gru_projection;
    bit clk = 0;
    always #5 clk = ~clk;
    logic rst, load_valid, start_valid, read_req_valid, read_rsp_ready;
    logic load_ready, start_ready, read_req_ready, read_rsp_valid, protocol_error;
    logic [529:0] load_payload;
    logic [6:0] start_payload;
    logic [8:0] read_req_payload;
    logic [75:0] read_rsp_payload;
    logic [2:0] busy, done;

    b0001_06_gru_top dut (.*);

    function automatic integer vector_lane(input int word_index, lane);
        return ((7*word_index + 3*lane) % 23) - 11;
    endfunction

    function automatic integer weight_lane(input int engine, row, word_index, lane);
        return ((3*engine + 5*row + 7*word_index + 11*lane) % 29) - 14;
    endfunction

    task automatic load(input bit is_weight, input int engine, row, word_index);
        logic [511:0] word_data;
        word_data = '0;
        for (int lane = 0; lane < 16; lane++)
            word_data[16*lane +: 16] = is_weight ?
                16'(weight_lane(engine, row, word_index, lane)) :
                16'(vector_lane(word_index, lane));
        @(negedge clk);
        load_payload = {1'b0, is_weight, 2'(engine), 2'b00, 7'(row), 5'(word_index), word_data};
        load_valid = 1;
        do @(posedge clk); while (!load_ready);
    endtask

    task automatic check_row(input int engine, row);
        logic signed [47:0] expected_value;
        logic [75:0] held;
        expected_value = 0;
        for (int w = 0; w < 32; w++)
            for (int lane = 0; lane < 16; lane++)
                expected_value += 48'(vector_lane(w,lane) * weight_lane(engine,row,w,lane));
        @(negedge clk);
        read_req_valid = 1;
        read_req_payload = {2'(engine), 7'(row)};
        read_rsp_ready = 0;
        do @(posedge clk); while (!read_req_ready);
        @(negedge clk);
        read_req_valid = 0;
        do @(posedge clk); while (!read_rsp_valid);
        held = read_rsp_payload;
        if ($signed(held[64:1]) !== {{16{expected_value[47]}},expected_value} ||
            held[75:74] != 2'(engine) || held[73:67] != 7'(row) || !held[0])
            $fatal(1, "GRU engine=%0d row=%0d got=%h wanted=%0d",
                   engine,row,held,expected_value);
        repeat (3) begin
            @(posedge clk);
            if (!read_rsp_valid || held !== read_rsp_payload)
                $fatal(1, "GRU response changed under stall");
        end
        @(negedge clk); read_rsp_ready = 1;
        @(posedge clk);
    endtask

    initial begin
        rst = 1;
        repeat (3) @(posedge clk);
        @(negedge clk); rst = 0;
        for (int w=0; w<32; w++) load(0,0,0,w);
        for (int e=0; e<3; e++)
            for (int r=0; r<96; r++)
                for (int w=0; w<32; w++) load(1,e,r,w);
        @(negedge clk);
        load_valid = 0;
        start_payload = 7'b1000111;
        start_valid = 1;
        do @(posedge clk); while (!start_ready);
        @(negedge clk); start_valid = 0;
        do @(posedge clk); while (done != 3'b111);
        for (int e=0; e<3; e++)
            foreach (done[i]) check_row(e, 47*i);
        if (protocol_error) $fatal(1, "GRU legal commands raised protocol_error");
        $display("PASS GRU all three concurrent engines, 9 checked sums and response stalls");
        $finish;
    end

    initial begin
        #250000;
        $fatal(1, "GRU timeout load=%b/%b payload_addr=%0d busy=%b done=%b",
               load_valid, load_ready, load_payload[516:512],busy,done);
    end
endmodule
