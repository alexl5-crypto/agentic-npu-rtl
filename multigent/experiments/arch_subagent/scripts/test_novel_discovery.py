"""Offline tests for the study's two-submission policy; no model or EDA calls."""
import unittest
import novel_discovery as study


class RoundPolicy(unittest.TestCase):
    def test_first_implementation_failure_repair_is_round_one(self):
        state={'synthesis_failure':{'phase':'SYNTHESIS'},'ppa_iteration':0}
        update={'debugger_status':'REPAIR_PLAN_READY','rtl_task_type':'SYNTHESIS_REPAIR','history':[]}
        result=study.round_after_failure(state,update)
        self.assertEqual(result['ppa_iteration'],1)
        self.assertEqual(result['rtl_task_type'],'SYNTHESIS_REPAIR')

    def test_lint_repair_does_not_spend_physical_round(self):
        update={'debugger_status':'REPAIR_PLAN_READY','rtl_task_type':'FUNCTIONAL_REPAIR'}
        self.assertEqual(study.round_after_failure({'ppa_iteration':0},update),update)

    def test_no_third_implementation_after_second_failure(self):
        state={'ppa_iteration':1,'synthesis_failure':{'phase':'SYNTHESIS'}}
        def forbidden(_):raise AssertionError('Native repair dispatch must not run')
        self.assertEqual(study.terminal_route(state,forbidden),'synthesis_repair_exhausted')

    def test_first_failure_still_dispatches_debugger(self):
        state={'ppa_iteration':0,'synthesis_failure':{'phase':'SYNTHESIS'}}
        self.assertEqual(study.terminal_route(state,lambda _:'debugger'),'debugger')

    def test_successful_round_one_can_finalize(self):
        self.assertEqual(study.terminal_route({'ppa_iteration':1},lambda _:'ppa_optimizer'),'ppa_optimizer')

    def test_second_repair_cannot_reset_round_counter(self):
        with self.assertRaises(RuntimeError):
            study.round_after_failure({'ppa_iteration':1,'synthesis_failure':{'phase':'SYNTHESIS'}},
                                      {'debugger_status':'REPAIR_PLAN_READY'})


if __name__=='__main__':unittest.main()
