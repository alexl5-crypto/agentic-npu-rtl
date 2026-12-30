module b0001_08_beamforming_top #(
  parameter int ENGINES     = 4,
  parameter int ROWS        = 64,
  parameter int LANES       = 16,
  parameter int K_TOTAL     = 512,
  parameter int K_WORDS     = 32,
  parameter int LOAD_DATA_W = 512,
  parameter int ACC_W       = 48,
  parameter int COMB_W      = 49
) (
  input  logic                   clk,
  input  logic                   rst,
  input  logic                   cmd_valid,
  output logic                   cmd_ready,
  input  logic [7:0]             cmd_payload,
  input  logic                   loader_valid,
  output logic                   loader_ready,
  input  logic [LOAD_DATA_W-1:0] load_data,
  input  logic [1:0]             load_engine,
  input  logic [1:0]             load_operand,
  input  logic [5:0]             load_group,
  input  logic [4:0]             load_addr,
  input  logic                   read_req_valid,
  output logic                   read_req_ready,
  input  logic [15:0]            read_req_payload,
  output logic                   read_rsp_valid,
  input  logic                   read_rsp_ready,
  output logic [63:0]            read_rsp_payload,
  output logic [ENGINES-1:0]     status_busy,
  output logic [ENGINES-1:0]     status_done,
  output logic [ENGINES-1:0]     status_error
);

    localparam int WORD_COUNT=K_WORDS;
    wire [3:0] mask=cmd_payload[3:0];
    wire clear=cmd_payload[4];
    wire start_fire=cmd_valid && cmd_ready && cmd_payload[7:5]==0;
    wire [1:0] load_id=load_engine;
    wire is_vector=(load_operand==1);
    wire [5:0] load_row=load_group;
    wire [4:0] address=load_addr;
    wire [255:0] data=load_data[255:0];
    wire load_legal=(load_operand==0) || (is_vector && load_row==0);
    wire load_present=loader_valid && load_legal;
    wire [2:0] source=read_req_payload[2:0];
    wire [1:0] target=read_req_payload[4:3];
    wire [5:0] read_index=read_req_payload[10:5];
    wire read_legal=(read_req_payload[15:11]==0) &&
        (source==0 || ((source==4 || source==5) && target==0));
    wire take_read=read_req_valid && read_req_ready && read_legal;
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

    logic [1:0] pending;
    logic [2:0] source_q;
    logic [1:0] target_q;
    logic signed [48:0] selected_q;
    assign status_busy=busy;
    assign status_done=done;
    assign loader_ready=!busy[load_id];
    assign cmd_ready=!scanning && !(|(mask & busy));
    assign read_req_ready=(pending==0) && !read_rsp_valid &&
        (!read_legal || (source==0 ? done[target] : complex_valid));

    // A request captures the addressed row at the acceptance edge. Select
    // the winning engine one cycle later, then present the registered word.
    always_ff @(posedge clk) begin
        if (rst) begin
            pending<=0; read_rsp_valid<=0; status_error<=0;
        end else begin
            if (cmd_valid && cmd_ready && cmd_payload[7:5]!=0) status_error<='1;
            if (loader_valid && (!loader_ready || !load_legal)) status_error[load_id]<=1;
            if (read_req_valid && read_req_ready && !read_legal) status_error<='1;
            pending<={pending[0],take_read};
            if (take_read) begin source_q<=source; target_q<=target; end
            if (pending[0]) begin
                case (source_q)
                    4: selected_q<=re_value;
                    5: selected_q<=im_value;
                    default: selected_q<=49'($signed(raw[target_q]));
                endcase
            end
            if (pending[1]) begin
                read_rsp_payload<=64'($signed(selected_q));
                read_rsp_valid<=1;
            end else if (read_rsp_valid && read_rsp_ready) read_rsp_valid<=0;
        end
    end
    if (ENGINES!=4 || ROWS!=64 || LANES!=16 || K_TOTAL!=512 || K_WORDS!=32 ||
        LOAD_DATA_W!=512 || ACC_W!=48 || COMB_W!=49)
        initial $fatal(1,"Expected measured B1 beamforming dimensions");
endmodule
