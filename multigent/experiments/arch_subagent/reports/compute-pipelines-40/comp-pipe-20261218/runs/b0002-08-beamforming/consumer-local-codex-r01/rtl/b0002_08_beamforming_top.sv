module b0002_08_beamforming_top #(
    parameter int NUM_ENGINES   = 4,
    parameter int ROWS          = 64,
    parameter int LANES         = 16,
    parameter int K             = 1024,
    parameter int OPERAND_BANKS = 1,
    parameter int LOAD_DATA_W   = 512,
    parameter int ACC_W         = 48,
    parameter int OUT_W         = 49
) (
    input  logic                   clk,
    input  logic                   rst,
    input  logic                   load_ctrl_valid,
    output logic                   load_ctrl_ready,
    input  logic [31:0]            load_ctrl_payload,
    input  logic                   load_data_valid,
    output logic                   load_data_ready,
    input  logic [LOAD_DATA_W-1:0] load_data_payload,
    input  logic                   start_cmd_valid,
    output logic                   start_cmd_ready,
    input  logic [31:0]            start_cmd_payload,
    input  logic                   read_cmd_valid,
    output logic                   read_cmd_ready,
    input  logic [15:0]            read_cmd_payload,
    output logic                   read_rsp_valid,
    input  logic                   read_rsp_ready,
    output logic [63:0]            read_rsp_payload,
    output logic [NUM_ENGINES-1:0] busy_vec,
    output logic [NUM_ENGINES-1:0] done_vec,
    output logic                   error_flag
);

    localparam int WORD_COUNT=K/LANES;
    wire [3:0] mask=start_cmd_payload[11:8];
    wire clear=1;
    wire start_legal=start_cmd_payload[7:0]==8'h01 && start_cmd_payload[13:12]==0 && (|mask);
    wire start_fire=start_cmd_valid && start_cmd_ready;
    wire [1:0] load_id=load_ctrl_payload[3:2];
    wire is_vector=load_ctrl_payload[4];
    wire [5:0] load_row=load_ctrl_payload[10:5];
    wire [5:0] address=load_ctrl_payload[17:12];
    wire [255:0] data=load_data_payload[255:0];
    wire load_legal=(load_ctrl_payload[1:0]==0 && !load_ctrl_payload[11]);
    wire load_present=load_ctrl_valid && load_data_valid && load_legal;
    wire [1:0] source=read_cmd_payload[1:0];
    wire [1:0] target=read_cmd_payload[3:2];
    wire [5:0] read_index=read_cmd_payload[9:4];
    wire take_read=read_cmd_valid && read_cmd_ready;
    wire [3:0] busy, done;
    wire [383:0] scan [4];
    wire [2:0] scan_row;
    wire signed [47:0] raw [4];
    wire signed [48:0] re_value, im_value;
    wire complex_valid, scanning;
    for (genvar e=0;e<4;e++) begin : g_engine
        // Each addressed engine qualifies a load against its own busy state.
        // The public ready mux only reports admission to the source.
        cp_p3_beam_engine #(.WORDS(WORD_COUNT)) u_projection (
            .clk, .rst, .launch(start_fire && mask[e]), .clear(clear),
            .load(load_present && load_id==2'(e)), .vector_select(is_vector),
            .row(load_row), .word_index(address), .payload(data),
            .busy(busy[e]), .done(done[e]),
            .snapshot(take_read), .read_row(read_index), .scalar(raw[e]),
            .scan_row, .scan_data(scan[e])
        );
    end
    cp_p3_beam_combine u_complex (
        .clk, .rst, .full_launch(start_fire && &mask), .all_done(&done),
        .scan_row, .scan0(scan[0]), .scan1(scan[1]), .scan2(scan[2]), .scan3(scan[3]),
        .valid(complex_valid), .scanning, .snapshot(take_read), .read_row(read_index),
        .real_value(re_value), .imag_value(im_value)
    );

    logic [1:0] source_q, target_q;
    logic [5:0] index_q;
    logic signed [48:0] selected;
    assign busy_vec=busy;
    assign done_vec=done;
    assign load_ctrl_ready=load_legal && !busy[load_id] && load_data_valid;
    assign load_data_ready=load_legal && !busy[load_id] && load_ctrl_valid;
    assign start_cmd_ready=start_legal && !(|(busy & mask));
    // An unavailable source backpressures its request until a valid snapshot
    // exists. Legal done/idle reads transfer at the original one-edge rate.
    assign read_cmd_ready=!read_rsp_valid &&
        ((source==0) ? done[target] : ((source==3) || complex_valid));
    always_ff @(posedge clk) begin
        if (rst) begin read_rsp_valid<=0; error_flag<=0; end
        else begin
            if ((load_ctrl_valid && load_data_valid && (!load_legal || busy[load_id])) ||
                (start_cmd_valid && !start_cmd_ready)) error_flag<=1;
            if (start_fire) error_flag<=0;
            if (take_read) begin
                source_q<=source; target_q<=target; index_q<=read_index;
                read_rsp_valid<=1;
            end else if (read_rsp_valid && read_rsp_ready) read_rsp_valid<=0;
        end
    end
    always_comb begin
        case (source_q)
            0: selected=49'($signed(raw[target_q]));
            1: selected=re_value;
            2: selected=im_value;
            default: selected=0;
        endcase
    end
    assign read_rsp_payload={5'b0,index_q,target_q,source_q,selected};
    if (NUM_ENGINES!=4 || ROWS!=64 || LANES!=16 || K!=1024 || OPERAND_BANKS!=1 ||
        LOAD_DATA_W!=512 || ACC_W!=48 || OUT_W!=49)
        initial $fatal(1,"Expected measured B2 beamforming dimensions");
endmodule
