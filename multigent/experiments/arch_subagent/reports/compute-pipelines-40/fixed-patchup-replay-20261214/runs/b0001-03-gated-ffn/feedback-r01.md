Source inspection of the failed candidate:
{
  "status": "TRIGGERED",
  "issues": [
    {
      "module": "result_selector",
      "file": "result_selector.sv",
      "line": 91,
      "destination": "group_data_s1[gi]",
      "assignment": "group_data_s1[gi] <= group_data_comb[gi];",
      "accumulator_sources": [
        {
          "module": "gemm_engine",
          "signal": "acc_flat",
          "words": 2048
        },
        {
          "module": "gemm_engine",
          "signal": "pe_sum",
          "words": 2048
        },
        {
          "module": "result_selector",
          "signal": "acc_matrix_flat",
          "words": 2048
        }
      ],
      "max_raw_words_per_sink": 512,
      "registered_sinks": 4,
      "reason": "Raw words per registered capture exceed configured bound"
    }
  ],
  "registered_partition_candidates": [
    {
      "module": "result_selector",
      "file": "result_selector.sv",
      "line": 91,
      "destination": "group_data_s1[gi]",
      "assignment": "group_data_s1[gi] <= group_data_comb[gi];",
      "accumulator_sources": [
        {
          "module": "gemm_engine",
          "signal": "acc_flat",
          "words": 2048
        },
        {
          "module": "gemm_engine",
          "signal": "pe_sum",
          "words": 2048
        },
        {
          "module": "result_selector",
          "signal": "acc_matrix_flat",
          "words": 2048
        }
      ],
      "max_raw_words_per_sink": 512,
      "registered_sinks": 4
    }
  ]
}
