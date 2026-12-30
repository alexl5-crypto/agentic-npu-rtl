`timescale 1ns/1ps
module tb_gru_registered_load;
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

    bit patch_weight_2, patch_weight_0, patch_vector;
    logic signed [47:0] expected [3][96];
    int checked, loads;

    function automatic int vector_lane(input int w, lane);
        if (patch_vector && w == 0)
            return -500 + 3*lane;
        return ((7*w + 3*lane) % 23) - 11;
    endfunction

    function automatic int weight_lane(input int engine, row, w, lane);
        if (patch_weight_2 && engine == 2 && row == 47 && w == 0)
            return 200 - 7*lane;
        if (patch_weight_0 && engine == 0 && row == 2 && w == 0)
            return 1024 + 13*lane;
        return ((3*engine + 5*row + 7*w + 11*lane) % 29) - 14;
    endfunction

    function automatic logic [529:0] operand(
        input bit is_weight, input int engine, row, w
    );
        logic [511:0] data;
        data = '1; // The ignored upper half must never substitute for low lanes.
        for (int lane = 0; lane < 16; lane++) begin
            data[16*lane +: 16] = is_weight ? 16'(weight_lane(engine,row,w,lane))
                                          : 16'(vector_lane(w,lane));
        end
        return {1'b0,is_weight,2'(engine),2'b00,7'(row),5'(w),data};
    endfunction

    task automatic load(input bit is_weight, input int e,r,w);
        @(negedge clk);
        load_valid = 1;
        load_payload = operand(is_weight,e,r,w);
        @(posedge clk);
        if (!load_ready) $fatal(1,"Idle loader inserted a bubble e=%0d row=%0d word=%0d",e,r,w);
        loads++;
    endtask

    task automatic expect_job(input logic [2:0] mask, input bit clear);
        logic signed [47:0] total;
        for (int e=0; e<3; e++)
            if (mask[e])
                for (int r=0; r<96; r++) begin
                    total = clear ? 0 : expected[e][r];
                    for (int w=0; w<32; w++)
                        for (int lane=0; lane<16; lane++)
                            total += 48'(vector_lane(w,lane) * weight_lane(e,r,w,lane));
                    expected[e][r] = total;
                end
    endtask

    // The acceptance edge is concurrent with an optional final operand write.
    task automatic start(
        input logic [2:0] mask, input bit clear, input bit with_load,
        input logic [529:0] final_operand
    );
        @(negedge clk);
        load_valid = with_load;
        load_payload = final_operand;
        start_payload = {clear,3'b000,mask};
        start_valid = 1;
        @(posedge clk);
        if (!start_ready || (with_load && !load_ready))
            $fatal(1,"Start arbitration rejected an idle start or simultaneous final load");
        if (with_load) loads++;
        #1;
        if (busy !== mask || (done & mask) != 0)
            $fatal(1,"Expected immediate public busy %b and cleared selected done, got %b/%b",mask,busy,done);
        @(negedge clk);
        load_valid = 0;
        start_valid = 0;
    endtask

    task automatic await_done(input logic [2:0] mask, input int elapsed);
        int cycles;
        cycles = elapsed;
        while ((done & mask) != mask && cycles < 64) begin
            @(posedge clk); #1;
            cycles++;
        end
        if ((done & mask) != mask || busy != 0)
            $fatal(1,"GRU job missed 64-cycle completion contract");
        $display("GRU mask=%b done by %0d clocks",mask,cycles);
    endtask

    task automatic read_row(
        input int e,r, input bit expect_done, expect_busy, input int stall_cycles
    );
        logic [75:0] held;
        logic signed [63:0] wanted;
        wanted = {{16{expected[e][r][47]}},expected[e][r]};
        @(negedge clk);
        read_req_valid = 1;
        read_req_payload = {2'(e),7'(r)};
        read_rsp_ready = (stall_cycles == 0);
        @(posedge clk);
        if (!read_req_ready) $fatal(1,"Idle response path rejected the sole request");
        @(negedge clk);
        read_req_valid = 0;
        do @(posedge clk); while (!read_rsp_valid);
        held = read_rsp_payload;
        if (held[75:74] !== 2'(e) || held[73:67] !== 7'(r) ||
            held[66] !== expect_done || held[65] !== expect_busy ||
            held[0] !== (expect_done && !expect_busy))
            $fatal(1,"Bad GRU status e=%0d row=%0d payload=%h",e,r,held);
        if (expect_done && !expect_busy && $signed(held[64:1]) !== wanted)
            $fatal(1,"Bad GRU sum e=%0d row=%0d got=%0d want=%0d",e,r,$signed(held[64:1]),wanted);
        if (expect_done && !expect_busy) checked++;
        if (stall_cycles != 0) begin
            repeat (stall_cycles) begin
                @(posedge clk);
                if (!read_rsp_valid || read_rsp_payload !== held)
                    $fatal(1,"GRU response changed under backpressure");
            end
            @(negedge clk);
            read_rsp_ready = 1;
            @(posedge clk);
        end
    endtask

    initial begin
        rst = 1;
        load_valid = 0;
        start_valid = 0;
        read_req_valid = 0;
        read_rsp_ready = 0;
        repeat (3) @(negedge clk);
        rst = 0;

        for (int w=0; w<32; w++) load(0,0,0,w);
        for (int w=0; w<32; w++)
            for (int r=0; r<96; r++)
                for (int e=0; e<3; e++) load(1,e,r,w);
        patch_weight_2 = 1;
        expect_job(3'b111,1);
        start(3'b111,1,1,operand(1,2,47,0));
        await_done(3'b111,0);
        if (protocol_error) $fatal(1,"Legal back-to-back loads/start caused error");
        for (int e=0; e<3; e++)
            for (int r=0; r<96; r++)
                read_row(e,r,1,0,(r%19 == 0) ? 3 : 0);

        // Repeat only engine 1 with no clear. Overwrite the first vector word
        // on the same edge as accepted start. Other engines retain their sums.
        patch_vector = 1;
        expect_job(3'b010,0);
        start(3'b010,0,1,operand(0,0,0,0));
        @(negedge clk);
        load_valid = 1;
        load_payload = {2'b01,2'b00,2'b00,7'd2,5'd0,512'b0};
        start_valid = 1;
        start_payload = 7'b1000001;
        @(posedge clk);
        if (load_ready || start_ready) $fatal(1,"Busy cohort accepted an intervening load or start");
        @(negedge clk);
        if (!protocol_error) $fatal(1,"Busy load/start failed to set sticky protocol_error");
        load_valid = 0;
        start_valid = 0;
        read_row(1,47,0,1,2);
        await_done(3'b010,12);
        for (int e=0; e<3; e++)
            for (int r=0; r<96; r++)
                read_row(e,r,1,0,(r%17 == 0) ? 2 : 0);

        // The write accepted immediately before reset must persist in the
        // unreset operands. Pending computation and status must be invalidated.
        patch_weight_0 = 1;
        load(1,0,2,0);
        @(negedge clk);
        load_valid = 0;
        rst = 1;
        @(negedge clk);
        if (protocol_error || busy != 0 || done != 0 || read_rsp_valid)
            $fatal(1,"Reset failed to clear GRU status");
        rst = 0;
        expect_job(3'b001,1);
        start(3'b001,1,0,530'b0);
        await_done(3'b001,0);
        for (int r=0; r<96; r++) read_row(0,r,1,0,0);
        read_row(2,47,0,0,3);
        if (protocol_error) $fatal(1,"Legal post-reset operation raised protocol_error");
        $display("PASS GRU registered load: %0d accepted loads and %0d exact row sums",loads,checked);
        $finish;
    end

    initial begin
        #300000;
        $fatal(1,"Timeout load=%b/%b busy=%b done=%b",load_valid,load_ready,busy,done);
    end
endmodule
