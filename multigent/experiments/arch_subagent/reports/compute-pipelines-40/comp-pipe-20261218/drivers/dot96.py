from assemble import assemble,lib
old=(lib/'tests/tb_p2_dot64_500.sv').read_text()
new=old.replace('tb_p2_dot64_500','tb_p3_dot96').replace('1023:0','1535:0').replace('<64;','<96;').replace('id<68','id<100').replace('dot64','dot96')
(lib/'tests/tb_p3_dot96.sv').write_text(new)
assemble(0,'tb_p3_dot96',['cp_p2_dot_tree','cp_credit_sink'], """
The original 300 MHz top propagated out_ready through a 2.440 ns enable path to multiplier sum registers. Remove that combinational dependence by reserving one result slot per accepted pair and allowing the datapath to run continuously. The 96 signed products reduce over seven registered levels. Odd leftover lanes add an explicit zero. The final 39-bit internal value covers 96 × 2^30, and extends to 48 signed bits. Tags and valid follow exactly the same 10 internal registers. The 16-slot queue supports an 11-edge transfer latency with a ready sink. Keep the full input width and one transaction per clock. Test all lane positions, signed extrema, random beats, stalls and in-flight reset.
""", """
    cp_p2_dot_tree #(.LANES(FEATURE_COUNT),.ELEM_W(LANE_WIDTH),
        .TAG_W(TAG_WIDTH),.SUM_W(SUM_WIDTH),.DEPTH(16),.REGISTER_LINKS(0)) core (.*);
""")
