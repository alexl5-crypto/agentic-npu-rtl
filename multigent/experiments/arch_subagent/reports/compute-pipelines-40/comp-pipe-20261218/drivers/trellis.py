from assemble import assemble
assemble(4,'tb_p3_trellis',['cp_p3_trellis','cp_credit_sink'],"""
The 350 MHz archived metric-to-metric recurrence has 7 levels including 5 carry blocks. Its add, clamp, compare and feedback all precede the next state update. Keep all 64 states concurrent and leave one clock inside the feedback path. Register each step's input costs. Compare 25-bit sums in parallel with saturation, correcting the decision bit when both reach the maximum. The selected numeric minimum remains exact and ties select predecessor zero. Reserve a response slot when the step is accepted, so downstream stalls never gate the recurrence after admission. Busy remains set until the last response retires. Check saturation, exact ties, both extreme predecessor choices, stalls and reset against a step-by-step 32-bit oracle.
""","""
    cp_p3_trellis #(.N(STATE_COUNT),.MW(METRIC_W),.CW(COST_W),
       .TW(TAG_W),.SW(STEP_W)) core(.*);
""")
