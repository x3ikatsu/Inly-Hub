import unittest, json
from score import verdict, build, case_score
def case(total, **kw):
    c = {"case_id": "t", "student_blind_answer": "x", "blind": True, "score": {"total": total, "max": 1}}
    c.update(kw); return json.dumps(c)
class T(unittest.TestCase):
    def test_edge_fail(self): self.assertEqual(verdict([0.8599])[1], "FAIL")
    def test_edge_pass(self): self.assertEqual(verdict([0.86])[1], "PASS")
    def test_no_rounding(self): self.assertEqual(verdict([0.86, 0.8599])[1], "FAIL")   # avg 0.85995
    def test_average_exact(self): self.assertEqual(verdict([0.9, 0.82])[1], "PASS")   # exactly 0.86
    def test_unavailable_is_zero(self):
        self.assertEqual(case_score(json.loads(case(1.0, student_unavailable=True))), 0.0)
        self.assertEqual(build([case(1.0), case(1.0, student_blind_answer="")])["status"], "FAIL")
    def test_no_dropping(self): self.assertEqual(build([case(1.0), case(0.0)])["average"], 0.5)
    def test_contaminated_listed_not_scored(self):
        sc = build([case(1.0), case(0.0, contaminated=True)])
        self.assertEqual((sc["cases"], sc["scored_cases"], sc["contaminated_cases"], sc["status"]), (2, 1, 1, "PASS"))
    def test_empty(self): self.assertEqual(build([])["status"], "FAIL")
unittest.main(verbosity=1)
