"""Check provenance of review copies without granting any release status."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from scripts.build_audio_rights_ledger import build

ROOT = Path(__file__).resolve().parents[1]
RIGHTS = ROOT / "docs/audio/rights"
LENS = ROOT / "spectacles/WaykinLens/Assets/Audio"


class AudioInventoryTests(unittest.TestCase):
    def test_every_lens_wav_matches_a_recorded_master_and_conversion(self):
        ledger = json.loads((RIGHTS / "AUDIO_RIGHTS_LEDGER.json").read_text(encoding="utf-8"))
        conversions = json.loads((RIGHTS / "LENS_CONVERSIONS.json").read_text(encoding="utf-8"))["files"]
        masters = {item["path"]: item for item in ledger["assets"]}
        paths = sorted(p.relative_to(ROOT).as_posix() for p in LENS.rglob("*.wav"))
        self.assertEqual(sorted(item["output"] for item in conversions), paths)
        self.assertEqual(len(paths), 9)
        for item in conversions:
            source = "App/Resources/Audio/" + Path(item["output"]).name
            self.assertEqual(item["source"], source)
            self.assertEqual(item["source_sha256"], masters[source]["master_sha256"])
            for role in ("source", "output"):
                digest = hashlib.sha256((ROOT / item[role]).read_bytes()).hexdigest()
                self.assertEqual(item[role + "_sha256"], digest, item[role])

    def test_pending_evidence_is_distinct_from_a_missing_or_changed_file(self):
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            audio = base / "review" / "audio"
            audio.mkdir(parents=True)
            sample = audio / "test.wav"
            sample.write_bytes(b"fixture")
            ledger = build(base, audio, "test", "TEST", "ai_generated", "fixture")
            self.assertEqual(ledger["assets"][0]["path"], "review/audio/test.wav")
            (base / "ledger.json").write_text(json.dumps(ledger), encoding="utf-8")

            def check():
                run = subprocess.run([sys.executable, str(ROOT / "scripts/validate_audio_rights.py"),
                                      "--root", folder, "--ledger", "ledger.json", "--sounds", "review/audio",
                                      "--json"], capture_output=True, text=True)
                self.assertEqual(run.returncode, 1, run.stderr)
                result = json.loads(run.stdout)
                self.assertEqual(result["gate"], "BLOCKED")
                self.assertFalse(result["warnings"])
                return "\n".join(result["errors"])

            errors = check()
            self.assertIn("pending_evidence", errors)
            self.assertNotIn("no rights ledger record", errors)
            self.assertNotIn("hash mismatch", errors)
            sample.write_bytes(b"new audio")
            self.assertIn("hash mismatch", check())
            (audio / "new.wav").write_bytes(b"another file")
            self.assertIn("new.wav: ships but has no rights ledger record", check())
