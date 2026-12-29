"""Compile the staged adapter against in-memory fixtures, without ReminderKit."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SOURCE = Path(__file__).resolve().parents[1] / "experiments" / "hierarchy"


@unittest.skipUnless(sys.platform == "darwin", "requires Foundation and clang")
class HierarchyExperiment(unittest.TestCase):
    def test_synthetic_round_trip_and_failures(self):
        with tempfile.TemporaryDirectory() as work:
            binary = Path(work) / "hierarchy"
            subprocess.run(
                ["/usr/bin/xcrun", "clang", "-fobjc-arc", "-Wall", "-Werror",
                 "-framework", "Foundation", "Hierarchy.m", "Synthetic.m",
                 "-o", str(binary)], cwd=SOURCE, check=True, timeout=60,
            )
            subprocess.run([str(binary)], cwd=work, check=True, timeout=10)
