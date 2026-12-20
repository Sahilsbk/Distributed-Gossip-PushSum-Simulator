"""Tests of both CLI variants and graph construction."""
import math
import os
from pathlib import Path
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
ENV = dict(os.environ, ERL_FLAGS="+S 4:4 +SDcpu 2 +SDio 2")


def run(*args, check=True):
    return subprocess.run([str(ROOT / "gossip"), *map(str, args)], cwd=ROOT,
                          env=ENV, capture_output=True, text=True,
                          check=check, timeout=15)


def parse(output):
    return dict(line.split(": ", 1) for line in output.splitlines() if ": " in line)


class SimulatorTests(unittest.TestCase):
    def test_topology_invariants(self):
        # Inspect actual topology maps from both implementations.
        # Every outgoing ID is valid and unique; no self-loops.
        expression = """
        lists:foreach(fun(M) ->
          lists:foreach(fun(T) ->
            {N, G} = M:build_topology(10, T),
            Expected = case T of grid2d -> 16; imp2d -> 16; _ -> 10 end,
            true = (N =:= Expected),
            true = (map_size(G) =:= N),
            maps:foreach(fun(I, Ns) ->
              true = (length(Ns) =:= length(lists:usort(Ns))),
              true = lists:all(fun(J) -> J >= 1 andalso J =< N andalso J =/= I end, Ns),
              D = length(Ns),
              case T of
                full -> true = (D =:= N-1);
                line -> true = (D =:= case I of 1 -> 1; N -> 1; _ -> 2 end);
                grid2d -> true = (D >= 2 andalso D =< 4);
                imp2d -> true = (D >= 3 andalso D =< 5)
              end
            end, G)
          end, [full,line,grid2d,imp2d])
        end, [gossip_baseline,gossip_simulator]), halt(0).
        """
        result = subprocess.run(["erl", "-noshell", "-pa", "ebin", "-eval", expression],
                                cwd=ROOT, env=ENV, capture_output=True, text=True, timeout=15)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_single_actor_gossip(self):
        for args in ((), ("--baseline",)):
            fields = parse(run(*args, 1, "full", "gossip").stdout)
            self.assertEqual(fields["Status"], "converged")
            self.assertEqual(fields["Actors informed"], "1")

    def test_single_actor_push_sum(self):
        for args in ((), ("--baseline",)):
            fields = parse(run(*args, 1, "full", "push-sum").stdout)
            self.assertEqual(fields["Status"], "converged")
            self.assertEqual(fields["Actors locally stable"], "1")
            self.assertEqual(float(fields["Expected average"]), 1.0)
            self.assertEqual(float(fields["Maximum ratio error among completed actors"]), 0.0)

    def test_two_actor_gossip(self):
        fields = parse(run(2, "line", "gossip", 0, 3).stdout)
        self.assertEqual(fields["Status"], "converged")
        self.assertEqual(fields["Actors informed"], "2")

    def test_two_actor_push_sum(self):
        for args in ((), ("--baseline",)):
            fields = parse(run(*args, 2, "full", "push-sum", 0, 5).stdout)
            self.assertEqual(fields["Status"], "converged")
            self.assertEqual(fields["Actors locally stable"], "2")
            self.assertLess(float(fields["Maximum ratio error among completed actors"]), 1e-8)

    def test_total_node_failure_and_grid_rounding(self):
        fields = parse(run(5, "2D", "gossip", 1, 2).stdout)
        self.assertEqual(fields["Nodes actual"], "9")
        self.assertEqual(fields["Failed actors"], "9")
        self.assertEqual(fields["Actors informed"], "0")
        self.assertEqual(fields["Status"], "completed_with_failures")

    def test_permanent_link_failure_timeout(self):
        fields = parse(run(2, "line", "gossip", 0, 1, 0, 1, 100).stdout)
        self.assertEqual(fields["Status"], "timeout")
        self.assertEqual(fields["Actors informed"], "1")
        elapsed = int(fields["Elapsed time"].split()[0])
        self.assertGreaterEqual(elapsed, 900000)
        self.assertLess(elapsed, 4000000)

    def test_push_sum_timeout_stable_count(self):
        # Permanently disabled outbound links prevent mass transfer.
        fields = parse(run(2, "line", "push-sum", 0, 1, 0, 1, 100).stdout)
        self.assertEqual(fields["Status"], "timeout")
        self.assertEqual(fields["Actors locally stable"], "0")

    def test_invalid_arguments(self):
        for args in ((0, "full", "gossip"), (2, "bad", "gossip"),
                     (2, "full", "bad"), (2, "full", "gossip", 2),
                     (2, "full", "gossip", 0, 1, 0.6, 0.6, 100)):
            self.assertNotEqual(run(*args, check=False).returncode, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
