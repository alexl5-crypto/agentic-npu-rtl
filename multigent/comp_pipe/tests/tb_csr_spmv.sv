`timescale 1ns/1ps
module tb_csr_spmv;
    logic clk = 0;
    always #5 clk = !clk;

    logic rst = 1;
    logic load_valid = 0, load_ready;
    logic [1:0] load_kind = 0;
    logic [8:0] load_addr = 0;
    logic [31:0] load_data = 0;
    logic start_valid = 0, start_ready, busy;
    logic [15:0] job_tag = 0;
    logic out_valid, out_ready = 0;
    logic [4:0] out_row;
    logic signed [47:0] out_value;
    logic [15:0] out_job_tag;
    compute_top dut (.*);

    int row_ptr[33], columns[512];
    logic signed [15:0] vector_data[256], values[512];
    longint signed golden[32];
    int rows_checked = 0;
    logic [31:0] seed = 32'h7a15_d527;

    function automatic logic [31:0] random_word();
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        return seed;
    endfunction

    task automatic program_word(input logic [1:0] kind, input int addr, input logic [31:0] word);
        @(negedge clk);
        load_valid = 1;
        load_kind = kind;
        load_addr = 9'(addr);
        load_data = word;
        @(posedge clk);
        if (!load_ready || start_ready) $fatal(1, "Load arbitration failed at kind=%0d addr=%0d", kind, addr);
        @(negedge clk);
        load_valid = 0;
    endtask

    task automatic setup_job(input int pattern);
        int remaining, count, bound;
        int signed x, w;
        logic [31:0] encoded;
        row_ptr[0] = 0;
        remaining = (pattern == 3) ? 487 : 512;
        for (int row = 0; row < 32; row++) begin
            case (pattern)
                0: count = 0;                       // Masked zero batch and uninitialized operands.
                1: count = (row == 31) ? 512 : 0;   // Skew plus terminal pointer 512.
                2: count = 16;                      // Full 512 with repeated vector-column reads.
                default: begin                       // Odd tails and empty rows.
                    bound = remaining < 31 ? remaining : 31;
                    count = (row == 31) ? remaining : int'(random_word() % (bound+1));
                    remaining -= count;
                end
            endcase
            row_ptr[row+1] = row_ptr[row] + count;
        end
        for (int i = 0; i < 33; i++)
            program_word(2'b01, i, 32'(row_ptr[i]));

        if (pattern != 0) begin
            for (int i = 0; i < 256; i++) begin
                vector_data[i] = (i % 3 == 0) ? -16'sd32768 : 16'(random_word());
                program_word(2'b00, i, {16'b0, vector_data[i]});
            end
            for (int i = 0; i < row_ptr[32]; i++) begin
                columns[i] = (pattern == 2) ? 255 : int'(random_word() & 32'hff);
                values[i] = (i % 5 == 0) ? -16'sd32768 : 16'(random_word());
                encoded = {8'b0, 8'(columns[i]), values[i]};
                program_word(2'b10, i, encoded);
            end
        end
        for (int row = 0; row < 32; row++) begin
            golden[row] = 0;
            for (int nz = row_ptr[row]; nz < row_ptr[row+1]; nz++) begin
                x = int'(vector_data[columns[nz]]);
                w = int'(values[nz]);
                golden[row] += longint'(x) * longint'(w);
            end
        end
    endtask

    task automatic start_job(input logic [15:0] tag);
        @(negedge clk);
        job_tag = tag;
        start_valid = 1;
        @(posedge clk);
        if (!start_ready) $fatal(1, "Job start rejected while idle");
        @(negedge clk);
        start_valid = 0;
    endtask

    task automatic check_job(input int pattern, input logic [15:0] tag, input bit stalls);
        int row, cycles;
        bit held;
        logic [68:0] stalled_payload;
        setup_job(pattern);
        start_job(tag);
        row = 0;
        cycles = 0;
        held = 0;
        while (row < 32 && cycles < 900) begin
            out_ready = !stalls || ((cycles % 37) < 12 && (random_word() % 5 != 0));
            @(posedge clk);
            cycles++;
            if (!busy || load_ready || start_ready) $fatal(1, "Job exposed another admission while active");
            if (held && (!out_valid || {out_row,out_value,out_job_tag} !== stalled_payload))
                $fatal(1, "Output changed under backpressure");
            held = out_valid && !out_ready;
            if (held) stalled_payload = {out_row,out_value,out_job_tag};
            if (out_valid && out_ready) begin
                if (out_row !== 5'(row) || out_job_tag !== tag || out_value !== 48'(golden[row]))
                    $fatal(1, "Pattern %0d row %0d expected %0d, got row %0d value %0d tag %h", pattern, row,
                           golden[row], out_row, out_value, out_job_tag);
                row++;
                rows_checked++;
            end
            @(negedge clk);
        end
        if (row != 32) $fatal(1, "Job did not retire all rows");
        if (!stalls && cycles > 512) $fatal(1, "Job missed deadline: %0d clocks", cycles);
        if (busy || out_valid) $fatal(1, "Job did not leave busy at final accepted row");
        $display("CSR pattern=%0d nnz=%0d stalls=%0d finish=%0d", pattern, row_ptr[32], stalls, cycles);
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 0;
        check_job(0, 16'h1201, 0);
        check_job(1, 16'h1202, 0);
        check_job(2, 16'h1203, 0);
        check_job(3, 16'h1204, 1);
        start_job(16'hdead);
        repeat (11) @(negedge clk);
        rst = 1;
        repeat (2) @(negedge clk);
        if (out_valid || busy) $fatal(1, "Reset exposed an active result");
        rst = 0;
        check_job(2, 16'h1205, 1);
        $display("PASS CSR: %0d ordered results with signed products, collisions, zero rows, stalls and reset", rows_checked);
        $finish;
    end
endmodule
