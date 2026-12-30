// One camera's nearest-neighbour signed dot-product array. The controller
// advances the complete array at one k per clock and drains it before done.
module cp_p3_stereo_engine #(
    parameter int ROWS=40, COLS=56, K=64,
    parameter int RUN_EDGES=K+ROWS+COLS,
    parameter bit PAD_COLUMNS=0
) (
    input logic clk, rst,
    input logic wr, operand_b, group_hi,
    input logic [$clog2(K)-1:0] addr,
    input logic [511:0] load_data,
    input logic launch, fresh,
    output logic busy,done,
    input logic read_fire,
    input logic [11:0] read_index,
    output logic response_valid,
    input logic response_ready,
    output logic [63:0] response
);
    localparam int ADDR_W=$clog2(K);
    localparam int PHASE_W=$clog2(RUN_EDGES);
    localparam int DIAGS=ROWS+COLS-1;
    localparam int STRIDE=PAD_COLUMNS?64:COLS;
    localparam int COUNT=ROWS*STRIDE;
    logic [PHASE_W-1:0] phase;
    logic reading, read_valid;
    logic [ADDR_W-1:0] k;
    logic [DIAGS-1:0] clear_wave;
    // One clear bit moves one diagonal per clock. Its launch is the only
    // point at which the joint start decision enters the clear schedule.
    always_ff @(posedge clk) begin
        if(rst) begin
            phase<='0;
            k<='0;
            done<=0;
            busy<=0;
            reading<=0;
            read_valid<=0;
            clear_wave<='0;
        end else begin
            read_valid<=reading;
            clear_wave<={clear_wave[DIAGS-2:0],launch && fresh};
            if(launch) begin
                busy<=1;
                done<=0;
                phase<=0;
                k<=0;
                reading<=1;
            end else if(busy) begin
                if(reading) begin
                    if(k==ADDR_W'(K-1)) reading<=0;
                    else k<=k+1'b1;
                end
                if(phase==PHASE_W'(RUN_EDGES-1)) begin
                    busy<=0;
                    done<=1;
                end else phase<=phase+1'b1;
            end
        end
    end

    // A memory per A row and B column. A synchronous read issued on t
    // supplies a valid word to the skew network on t+1, including k=K-1.
    wire [ROWS*16-1:0] a_data,a_feed;
    wire [COLS*16-1:0] b_data,b_feed;
    for(genvar r=0;r<ROWS;r++) begin : a_row
        (* ram_style="block" *) logic [15:0] memory [0:K-1];
        logic [15:0] rd;
        always_ff @(posedge clk) begin
            if(wr && !operand_b && group_hi==(r>=32))
                memory[addr]<=load_data[(r%32)*16+:16];
            if(reading) rd<=memory[k];
        end
        assign a_data[r*16+:16]=rd;
    end
    for(genvar c=0;c<COLS;c++) begin : b_col
        (* ram_style="block" *) logic [15:0] memory [0:K-1];
        logic [15:0] rd;
        always_ff @(posedge clk) begin
            if(wr && operand_b && group_hi==(c>=32))
                memory[addr]<=load_data[(c%32)*16+:16];
            if(reading) rd<=memory[k];
        end
        assign b_data[c*16+:16]=rd;
    end
    cp_systolic_skew #(.LANES(ROWS),.DATA_W(16)) skew_a (
        .clk,.rst,.in_valid(read_valid),.in_data(a_data),.out_data(a_feed));
    cp_systolic_skew #(.LANES(COLS),.DATA_W(16)) skew_b (
        .clk,.rst,.in_valid(read_valid),.in_data(b_data),.out_data(b_feed));

    wire signed [15:0] a_bus [0:ROWS-1][0:COLS];
    wire signed [15:0] b_bus [0:ROWS][0:COLS-1];
    wire [47:0] words [0:COUNT-1];
    for(genvar c=0;c<COLS;c++) begin : north
        assign b_bus[0][c]=$signed(b_feed[c*16+:16]);
    end
    for(genvar r=0;r<ROWS;r++) begin : row
        assign a_bus[r][0]=$signed(a_feed[r*16+:16]);
        for(genvar c=0;c<COLS;c++) begin : col
            // Same enable for every PE in this head. There are no tile
            // boundaries in the forwarding chain and no stalled read gates.
            logic signed [15:0] east, south;
            (* use_dsp="yes" *) logic signed [31:0] product;
            logic signed [47:0] acc;
            always_ff @(posedge clk) begin
                if(rst) begin
                    east<='0;
                    south<='0;
                    product<='0;
                end else if(busy) begin
                    east<=a_bus[r][c];
                    south<=b_bus[r][c];
                    product<=a_bus[r][c]*b_bus[r][c];
                end
                if(rst || clear_wave[r+c]) acc<='0;
                else if(busy) acc<=acc+{{16{product[31]}},product};
            end
            assign a_bus[r][c+1]=east;
            assign b_bus[r+1][c]=south;
            assign words[r*STRIDE+c]=acc;
        end
        for(genvar j=COLS;j<STRIDE;j++) begin : padding
            assign words[r*STRIDE+j]='0;
        end
    end

    // The wrapper reserves a single outstanding reply. Register this
    // engine's index on acceptance. The leaf samples on the following
    // edge, before any same-request-edge launch can change the old sum.
    cp_p3_stereo_readout #(.COUNT(COUNT)) lookup (
        .clk,.rst,.read_fire,.read_index,.words,.response_valid,.response_ready,.response);
endmodule
