module compute_top #(
    parameter int unsigned M_COUNT         = 8,
    parameter int unsigned N_COUNT         = 8,
    parameter int unsigned K_COUNT         = 128,
    parameter int unsigned OUT_COUNT       = 64,
    parameter int unsigned LOAD_ADDR_COUNT = 1024,
    parameter int unsigned TAG_WIDTH       = 16,
    parameter int unsigned OUT_VALUE_WIDTH = 48
) (
    input  logic                         clk,
    input  logic                         rst,
    input  logic                         load_valid,
    output logic                         load_ready,
    input  logic [1:0]                   load_kind,
    input  logic [10:0]                  load_addr,
    input  logic [31:0]                  load_data,
    input  logic                         start_valid,
    output logic                         start_ready,
    input  logic [TAG_WIDTH-1:0]         job_tag,
    output logic                         busy,
    output logic                         out_valid,
    input  logic                         out_ready,
    output logic [2:0]                   out_row,
    output logic [2:0]                   out_col,
    output logic signed [OUT_VALUE_WIDTH-1:0] out_value,
    output logic [TAG_WIDTH-1:0]         out_job_tag
);

    localparam int unsigned K_W   = (K_COUNT   <= 1) ? 1 : $clog2(K_COUNT);
    localparam int unsigned OUT_W = (OUT_COUNT <= 1) ? 1 : $clog2(OUT_COUNT);

    typedef enum logic [1:0] {
        ST_IDLE    = 2'd0,
        ST_INIT    = 2'd1,
        ST_COMPUTE = 2'd2,
        ST_OUTPUT  = 2'd3
    } state_t;

    state_t state;

    // Persistent operand/config storage
    logic [7:0] A_storage [0:M_COUNT-1][0:K_COUNT-1];
    logic [7:0] B_storage [0:K_COUNT-1][0:N_COUNT-1];
    logic [7:0] zA_storage [0:M_COUNT-1];
    logic [7:0] zB_storage [0:N_COUNT-1];
    logic signed [31:0] bias_storage [0:N_COUNT-1];

    // Per-job state
    logic signed [OUT_VALUE_WIDTH-1:0] accum [0:M_COUNT-1][0:N_COUNT-1];
    logic [TAG_WIDTH-1:0] job_tag_reg;
    logic [K_W-1:0]       k_counter;
    logic [OUT_W-1:0]     out_index;
    logic                 busy_reg;

    logic load_fire;
    logic start_fire;
    logic out_fire;

    function automatic logic signed [17:0] affine_product_u8(
        input logic [7:0] a_u8,
        input logic [7:0] za_u8,
        input logic [7:0] b_u8,
        input logic [7:0] zb_u8
    );
        logic signed [8:0] a_diff;
        logic signed [8:0] b_diff;
        begin
            a_diff = $signed({1'b0, a_u8}) - $signed({1'b0, za_u8});
            b_diff = $signed({1'b0, b_u8}) - $signed({1'b0, zb_u8});
            affine_product_u8 = a_diff * b_diff;
        end
    endfunction

    // Combinational protocol/output logic
    always_comb begin
        load_ready  = (!rst) && (state == ST_IDLE);
        // Start is ready only when idle, not in reset, and not preempted by a same-cycle accepted load.
        start_ready = (!rst) && (state == ST_IDLE) && (!load_valid);

        out_valid   = (!rst) && (state == ST_OUTPUT);

        out_row     = 3'd0;
        out_col     = 3'd0;
        out_value   = '0;
        out_job_tag = job_tag_reg;

        if (state == ST_OUTPUT) begin
            out_row     = out_index / N_COUNT;
            out_col     = out_index % N_COUNT;
            out_value   = accum[out_index / N_COUNT][out_index % N_COUNT];
            out_job_tag = job_tag_reg;
        end
    end

    assign load_fire  = load_valid  && load_ready  && (!rst);
    assign start_fire = start_valid && start_ready && (!rst);
    assign out_fire   = out_valid   && out_ready   && (!rst);

    assign busy = busy_reg;

    // Sequential control/datapath
    always_ff @(posedge clk) begin : seq_main
        integer r;
        integer c;
        logic signed [17:0] prod;

        if (rst) begin
            state      <= ST_IDLE;
            busy_reg   <= 1'b0;
            k_counter  <= '0;
            out_index  <= '0;
            job_tag_reg <= '0;
        end else begin
            case (state)
                ST_IDLE: begin
                    if (load_fire) begin
                        case (load_kind)
                            2'b00: begin
                                // A[row,k], addr = row*128 + k, legal addr 0..1023
                                if (load_addr < LOAD_ADDR_COUNT) begin
                                    A_storage[load_addr[10:7]][load_addr[6:0]] <= load_data[7:0];
                                end
                            end

                            2'b01: begin
                                // B[k,col], addr = k*8 + col, legal addr 0..1023
                                if (load_addr < LOAD_ADDR_COUNT) begin
                                    B_storage[load_addr[9:3]][load_addr[2:0]] <= load_data[7:0];
                                end
                            end

                            2'b10: begin
                                // zero-points: addr 0..7 => zA[row], 8..15 => zB[col]
                                if (load_addr < 11'd8) begin
                                    zA_storage[load_addr[2:0]] <= load_data[7:0];
                                end else if (load_addr < 11'd16) begin
                                    zB_storage[load_addr[2:0]] <= load_data[7:0];
                                end
                            end

                            2'b11: begin
                                // bias[col], addr 0..7, full 32-bit signed payload
                                if (load_addr < 11'd8) begin
                                    bias_storage[load_addr[2:0]] <= $signed(load_data);
                                end
                            end

                            default: begin
                                // Unreachable for 2-bit load_kind; no action.
                            end
                        endcase
                    end else if (start_fire) begin
                        job_tag_reg <= job_tag;
                        busy_reg    <= 1'b1;
                        state       <= ST_INIT;
                    end
                end

                ST_INIT: begin
                    // Initialize all 64 accumulators from per-column bias.
                    for (r = 0; r < M_COUNT; r = r + 1) begin
                        for (c = 0; c < N_COUNT; c = c + 1) begin
                            accum[r][c] <= {{(OUT_VALUE_WIDTH-32){bias_storage[c][31]}}, bias_storage[c]};
                        end
                    end
                    k_counter <= '0;
                    state     <= ST_COMPUTE;
                end

                ST_COMPUTE: begin
                    // One k-step per cycle, all 64 lanes update concurrently.
                    for (r = 0; r < M_COUNT; r = r + 1) begin
                        for (c = 0; c < N_COUNT; c = c + 1) begin
                            prod = affine_product_u8(
                                A_storage[r][k_counter],
                                zA_storage[r],
                                B_storage[k_counter][c],
                                zB_storage[c]
                            );
                            accum[r][c] <= accum[r][c] + {{(OUT_VALUE_WIDTH-18){prod[17]}}, prod};
                        end
                    end

                    if (k_counter == K_COUNT-1) begin
                        out_index <= '0;
                        state     <= ST_OUTPUT;
                    end else begin
                        k_counter <= k_counter + 1'b1;
                    end
                end

                ST_OUTPUT: begin
                    if (out_fire) begin
                        if (out_index == OUT_COUNT-1) begin
                            busy_reg  <= 1'b0;
                            out_index <= '0;
                            state     <= ST_IDLE;
                        end else begin
                            out_index <= out_index + 1'b1;
                        end
                    end
                end

                default: begin
                    state      <= ST_IDLE;
                    busy_reg   <= 1'b0;
                    k_counter  <= '0;
                    out_index  <= '0;
                end
            endcase
        end
    end

endmodule
