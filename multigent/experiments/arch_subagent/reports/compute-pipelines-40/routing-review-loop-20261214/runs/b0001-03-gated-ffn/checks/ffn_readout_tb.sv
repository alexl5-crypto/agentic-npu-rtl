`timescale 1ns/1ps

module ffn_readout_tb;
    logic clk = 0;
    always #5 clk = ~clk;
    logic rst, cmd_valid, cmd_engine, cmd_operand, cmd_bank, cmd_group, rsp_ready;
    logic [511:0] cmd_data;
    logic [1:0] cmd_opcode, cmd_addr, cmd_row;
    logic [2:0] cmd_col;
    logic [1:0] cmd_start_mask, cmd_clear_mask;
    wire ready_parent, ready_candidate, valid_parent, valid_candidate;
    wire error_parent, error_candidate;
    wire [63:0] data_parent, data_candidate;
    wire [1:0] busy_parent, busy_candidate, done_parent, done_candidate;
    int checked_responses = 0;
    logic live_read = 0;
    logic signed [47:0] expected_snapshot;

    `define TOP_PORTS(S) \
        .clk(clk), .rst(rst), .cmd_valid(cmd_valid), .cmd_ready(ready_``S), \
        .cmd_data(cmd_data), .cmd_opcode(cmd_opcode), .cmd_engine(cmd_engine), \
        .cmd_operand(cmd_operand), .cmd_bank(cmd_bank), .cmd_group(cmd_group), \
        .cmd_addr(cmd_addr), .cmd_row(cmd_row), .cmd_col(cmd_col), \
        .cmd_start_mask(cmd_start_mask), .cmd_clear_mask(cmd_clear_mask), \
        .rsp_valid(valid_``S), .rsp_ready(rsp_ready), .rsp_data(data_``S), \
        .busy_mask(busy_``S), .done_pulse_mask(done_``S), .error_flag(error_``S), \
        .cmd_start_bank_a_mask(2'b0), .cmd_start_bank_b_mask(2'b0)
    b0001_03_gated_ffn_top_parent #(.GEMM_ROWS(4), .GEMM_COLS(8), .GEMM_K(4))
        parent_dut(`TOP_PORTS(parent));
    b0001_03_gated_ffn_top_candidate #(.GEMM_ROWS(4), .GEMM_COLS(8), .GEMM_K(4))
        candidate_dut(`TOP_PORTS(candidate));
    `undef TOP_PORTS

    // Observe actual accumulator state, rising-edge command acceptance and valid
    // responses. This checks readout transport, independent of GEMM arithmetic.
    always @(posedge clk) begin
        if (rst) begin
            live_read = 0;
        end else begin
            if ({ready_parent, valid_parent, error_parent, busy_parent, done_parent}
                !== {ready_candidate, valid_candidate, error_candidate, busy_candidate, done_candidate})
                $fatal(1, "Control diverged: t=%0t", $time);
            if (cmd_valid && ready_parent && cmd_opcode == 2) begin
                if (live_read) $fatal(1, "overlapping reads");
                live_read = 1;
                if (cmd_engine == 0)
                    expected_snapshot = parent_dut.GEN_ENG[0].u_engine.pe_sum[cmd_row][cmd_col];
                else
                    expected_snapshot = parent_dut.GEN_ENG[1].u_engine.pe_sum[cmd_row][cmd_col];
            end
            if (valid_parent) begin
                if (!live_read || data_parent !== 64'(expected_snapshot) || data_candidate !== data_parent)
                    $fatal(1, "Snapshot/data diverged: expected=%0h parent=%0h candidate=%0h",
                           expected_snapshot, data_parent, data_candidate);
                if (rsp_ready) begin
                    live_read = 0;
                    checked_responses++;
                end
            end
        end
    end

    task automatic send(input logic [1:0] op);
        cmd_opcode = op;
        cmd_valid = 1;
        do @(posedge clk); while (!ready_parent);
        @(negedge clk);
        cmd_valid = 0;
    endtask

    task automatic wait_done;
        do @(negedge clk); while (busy_parent != 0);
        // Allow done to initialize the top's result_valid_mask.
        repeat (2) @(negedge clk);
    endtask

    task automatic drain(input int wait_cycles);
        do @(negedge clk); while (!valid_parent);
        repeat (wait_cycles) @(negedge clk);
        rsp_ready = 1;
        @(negedge clk);
        rsp_ready = 0;
    endtask

    initial begin
        rst = 1;
        cmd_valid = 0;
        cmd_data = 0;
        cmd_opcode = 0;
        cmd_engine = 0;
        cmd_operand = 0;
        cmd_bank = 0;
        cmd_group = 0;
        cmd_addr = 0;
        cmd_row = 0;
        cmd_col = 0;
        cmd_start_mask = 0;
        cmd_clear_mask = 0;
        rsp_ready = 0;
        repeat (3) @(negedge clk);
        rst = 0;
        for (int e = 0; e < 2; e++) begin
            cmd_engine = 1'(e);
            for (int operand = 0; operand < 2; operand++) begin
                cmd_operand = 1'(operand);
                for (int term = 0; term < 4; term++) begin
                    cmd_addr = 2'(term);
                    for (int lane = 0; lane < 32; lane++)
                        cmd_data[lane*16 +: 16] = 16'((operand ? 7 : -3) * (1 + e + term + lane));
                    send(0);
                end
            end
        end
        cmd_start_mask = 2'b11;
        cmd_clear_mask = 2'b11;
        send(1);
        wait_done();
        if (parent_dut.GEN_ENG[0].u_engine.pe_sum[0][0] == 0)
            $fatal(1, "Test did not create a nonzero accumulator");

        // Read engine 0, then immediately start a clearing job in that same
        // engine while the response is in flight, and stall that response.
        cmd_engine = 0;
        send(2);
        cmd_start_mask = 2'b01;
        cmd_clear_mask = 2'b01;
        send(1);
        drain(7);
        wait_done();

        // Exercise repeated reads and both engines with changing coordinates.
        for (int n = 0; n < 32; n++) begin
            cmd_engine = 1'(n);
            cmd_row = 2'(n >> 1);
            cmd_col = 3'(n >> 2);
            send(2);
            drain(n % 3);
        end

        // A reset during a pending read must cancel that response in both.
        send(2);
        rst = 1;
        @(negedge clk);
        rst = 0;
        repeat (10) @(negedge clk);
        if (valid_parent || valid_candidate || live_read || checked_responses != 33)
            $fatal(1, "Bad reset cancellation or response count");
        $display("PASS: %0d sampled/held responses, earliest read-to-clear-start, reset flush", checked_responses);
        $finish;
    end

    initial begin
        #20000;
        $fatal(1, "Simulation timeout");
    end
endmodule
