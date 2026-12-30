"""Exercise the two historical misses with small, self-contained RTL models."""
from pathlib import Path
import tempfile
import unittest

from bounded_inspector import inspect_rtl


def inspect(source):
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder)
        (path / 'readout.sv').write_text(source)
        return inspect_rtl(path)


MATRIX = """module matrix #(parameter int ACC_W=48, parameter int ROWS=32, parameter int COLS=64)
    (input logic clk, input logic[4:0] row_select, input logic[3:0] low_col);
    logic signed [ACC_W-1:0] accum [0:ROWS-1][0:COLS-1];
    always_ff @(posedge clk)
        for (int r=0; r<ROWS; r++) begin
            for (int c=0; c<COLS; c++) begin
                accum[r][c] <= accum[r][c] + 1;
            end
        end
"""

WIDE_GROUPS = MATRIX + """
    localparam int GROUP = 16;
    localparam int COUNT = COLS/GROUP;
    logic signed [ACC_W-1:0] group_mux [0:COUNT-1];
    logic signed [ACC_W-1:0] read_data [0:COUNT-1];
    integer column;
    always_comb begin
        for (int g=0; g<COUNT; g++) begin
            group_mux[g] = '0;
            for (int r=0; r<ROWS; r++) begin
                for (int c=0; c<GROUP; c++) begin
                    column = g*GROUP+c;
                    if (row_select==r && low_col==c) begin
                        group_mux[g] = accum[r][column];
                    end
                end
            end
        end
    end
    always_ff @(posedge clk)
        for (int j=0; j<COUNT; j++) begin
            read_data[j] <= group_mux[j];
        end
endmodule
"""

COLUMNS = MATRIX + """
    logic signed [ACC_W-1:0] column_mux [0:COLS-1];
    logic signed [ACC_W-1:0] read_data [0:COLS-1];
    always_comb begin
        for (int c=0; c<COLS; c++) begin
            column_mux[c] = '0;
            for (int r=0; r<ROWS; r++) begin
                if (row_select==r) begin
                    column_mux[c] = accum[r][c];
                end
            end
        end
    end
    always_ff @(posedge clk)
        for (int j=0; j<COLS; j++) begin
            read_data[j] <= column_mux[j];
        end
endmodule
"""


class BoundedReadoutTest(unittest.TestCase):
    def test_wide_grouped_capture_is_not_exempt(self):
        result = inspect(WIDE_GROUPS)
        self.assertEqual(result['status'], 'TRIGGERED')
        issue, = result['issues']
        self.assertEqual((issue['registered_sinks'], issue['max_raw_words_per_sink']), (4, 512))

    def test_column_gather_passes_the_source_bound(self):
        result = inspect(COLUMNS)
        self.assertEqual(result['status'], 'NO_TRIGGER')
        partition, = result['registered_partition_candidates']
        self.assertEqual((partition['registered_sinks'], partition['max_raw_words_per_sink']), (64, 32))

    def test_unresolved_local_index_requires_review(self):
        source = COLUMNS.replace('accum[r][c];', 'accum[r][external_col];')
        result = inspect(source)
        self.assertEqual(result['status'], 'REVIEW_REQUIRED')
        self.assertIn('external_col', result['review_required'][0]['reason'])

    def test_branch_local_alias_cannot_establish_source_bound(self):
        source = WIDE_GROUPS.replace('column = g*GROUP+c;', 'if (g==0) begin column = g*GROUP+c; end')
        self.assertEqual(inspect(source)['status'], 'REVIEW_REQUIRED')

    def test_guarded_feedback_accumulator_drives_direct_hybrid_capture(self):
        result = inspect("""module gemv #(parameter int ROWS = 128)
            (input logic clk, input logic [127:0] sum_valid, input logic [6:0] row);
            logic signed [47:0] accum [0:ROWS-1];
            logic signed [47:0] read_data;
            always_ff @(posedge clk) begin
                for (int r=0; r<ROWS; r++) begin
                    if (sum_valid[r]) accum[r] <= accum[r]+1;
                end
                read_data <= accum[row];
            end
        endmodule""")
        self.assertEqual(result['status'], 'TRIGGERED')
        issue, = result['issues']
        self.assertEqual(issue['accumulator_sources'], [{'module': 'gemv', 'signal': 'accum', 'words': 128}])


if __name__ == '__main__':
    unittest.main()
