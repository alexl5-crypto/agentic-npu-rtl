"""Small specificity/regression checks before rules can spend physical/API budget."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]


def load(path,name):
    spec=importlib.util.spec_from_file_location(name,path)
    module=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


physical=load(ROOT/'rules/accumulator-readout/physical-followup/inspector.py','physical')
serial=load(ROOT/'rules/serial-dsp-reduction/inspector.py','serial')


class PhysicalSpecificity(unittest.TestCase):
    def inspect(self,log='Synthesis completed',lutram=0,fanout='| rst | 80000 | PORT |',spread=0):
        with tempfile.TemporaryDirectory() as directory:
            d=Path(directory)
            (d/'log').write_text(log)
            (d/'hierarchy').write_text(f'| engine | top | 100 | 100 | {lutram} | 0 | 100 | 0 | 0 | 0 | 8 |\n')
            (d/'fanout').write_text(fanout)
            (d/'geometry').write_text(json.dumps({'engines':{'0':{'tile_count':96,'half_height_or_more_tiles':spread}}}))
            return physical.inspect(**{k:d/k for k in ('log','hierarchy','fanout','geometry')})

    def test_missing_is_unknown(self):
        self.assertEqual(physical.inspect()['status'],'UNKNOWN')

    def test_reset_and_unrelated_lutram_do_not_trigger(self):
        self.assertEqual(self.inspect(lutram=100)['status'],'NO_TRIGGER')

    def test_bram_warning_requires_actual_lutram(self):
        warning='WARNING: [Synth 8-6849] Infeasible ram_style block, trying LUTRAM'
        self.assertEqual(self.inspect(log=warning)['status'],'NO_TRIGGER')
        self.assertEqual(self.inspect(log=warning,lutram=100)['issues'][0]['rule'],'REQUESTED_BRAM_FELL_BACK_TO_LUTRAM')

    def test_large_address_fanout_triggers(self):
        self.assertEqual(self.inspect(fanout='| command[12] | 43246 | PORT |')['issues'][0]['rule'],'BROAD_NONCLOCK_COMMAND_DISTRIBUTION')

    def test_small_scatter_sample_does_not_overgeneralize(self):
        self.assertEqual(self.inspect(spread=13)['status'],'NO_TRIGGER')
        self.assertEqual(self.inspect(spread=41)['issues'][0]['rule'],'LOGICAL_READOUT_TILES_NOT_PHYSICALLY_LOCAL')


class SerialSpecificity(unittest.TestCase):
    def paths(self,depth=16,slack=-5,stage='routed'):
        return [{'rank':i+1,'dsp_alu':depth,'slack_ns':slack,'stage':stage} for i in range(10)]

    def test_deep_repeated_routed_miss_triggers(self):
        self.assertEqual(serial.inspect_paths(self.paths())['status'],'TRIGGERED_REPORT_CANDIDATE')

    def test_placed_only_is_unknown(self):
        self.assertEqual(serial.inspect_paths(self.paths(stage='placed'))['status'],'UNKNOWN')

    def test_passing_is_not_targeted(self):
        self.assertEqual(serial.inspect_paths(self.paths(slack=0.2))['status'],'NO_TRIGGER')

    def test_one_outlier_is_not_dominant_family(self):
        paths=self.paths(depth=0)
        paths[0]['dsp_alu']=16
        self.assertEqual(serial.inspect_paths(paths)['status'],'NO_TRIGGER')

    def test_carry_or_shallow_dsp_family_not_conflated(self):
        self.assertEqual(serial.inspect_paths(self.paths(depth=1))['status'],'NO_TRIGGER')


if __name__=='__main__':unittest.main()
