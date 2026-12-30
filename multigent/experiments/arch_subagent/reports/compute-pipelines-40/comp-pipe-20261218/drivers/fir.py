from assemble import assemble
assemble(1,'tb_p3_fir',['cp_p3_fir_bank','cp_p2_dot_tree','cp_credit_sink'], """
The baseline's final valid register stalls earlier DSP registers through 1.999 ns of routing at 350 MHz. Give the eight dot trees identical reservation counts and a shared atomic handshake. Only input acceptance advances the per-channel delay line. Mask missing coefficients with 31 validity bits to avoid clearing the history. The products and all five pairwise reduction levels always advance, with an ordered credit queue per channel. Results transfer in nine edges with a ready sink. Compare against eight scalar time-domain convolutions with new coefficients on every transfer, reset during a stall and full-rate delivery.
""", """
    cp_p3_fir_bank #(.CHANNELS(CHANNELS),.TAPS(TAPS),.W(SAMPLE_WIDTH),
        .TAG(TAG_WIDTH),.ACC(ACC_WIDTH)) bank(.*);
""")
