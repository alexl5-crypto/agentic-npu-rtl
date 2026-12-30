from assemble import assemble
assemble(2,'tb_p3_sort',['cp_p3_stable_sort','cp_credit_sink'],"""
At 350 MHz the last stage's valid bit used 2.298 ns of routing to control the payload enables. Reserve one output word when accepting a batch. Carry keys, lane indices and payloads through a free-running bitonic network. Register the swap decision separately from each exchange. Compare unsigned key and source index only. The 15 layers plus one input register feed a 64-slot credit queue, yielding exactly 32 clocks from acceptance to transfer under continuous readiness. Check stability with duplicate keys and arbitrary payloads against a sequential insertion sort.
""","""
    cp_p3_stable_sort #(.LOG_N(LANE_INDEX_WIDTH),.KW(KEY_WIDTH),
      .PW(PAYLOAD_WIDTH),.TW(TAG_WIDTH)) network(.*);
""")
