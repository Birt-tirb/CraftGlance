"""Exercise the release CLI against disposable project trees."""

import io
import runpy
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from zipfile import ZipFile


class PackageTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name).resolve()
        self.script = root / "package.py"
        self.script.write_bytes((Path(__file__).resolve().parents[1] / "package.py").read_bytes())
        addon = root / "CraftGlance"
        addon.mkdir()
        self.output = root / "dist" / "CraftGlance-0.5.2.zip"
        self.files = {
            "CraftGlance_Camelot.toc": b"## Version: 0.5.2\n\nInventory.lua\nMaterials.lua\nPanel.lua\n",
            "Inventory.lua": b"-- inventory",
            "Materials.lua": b"-- materials",
            "Panel.lua": b"-- panel",
            "LICENSE": b"MIT License",
            "README.md": b"# CraftGlance",
            "TESTING.md": b"# Verification",
        }
        for name, data in self.files.items():
            folder = addon if name.endswith((".lua", ".toc")) else root
            (folder / name).write_bytes(data)
        self.build()
        self.original = self.output.read_bytes()

    def build(self):
        output = io.StringIO()
        with redirect_stdout(output):
            runpy.run_path(str(self.script), run_name="__main__")
        self.assertEqual(output.getvalue().strip(), str(self.output))

    def assert_previous_release_preserved(self):
        self.assertEqual(self.output.read_bytes(), self.original)
        self.assertEqual(list(self.output.parent.iterdir()), [self.output])

    def test_successful_rebuild_verifies_all_files(self):
        self.files["README.md"] = b"Updated release instructions"
        (self.script.parent / "README.md").write_bytes(self.files["README.md"])
        self.build()
        with ZipFile(self.output) as archive:
            self.assertIsNone(archive.testzip())
            self.assertEqual(archive.namelist(), [f"CraftGlance/{name}" for name in self.files])
            for name, data in self.files.items():
                self.assertEqual(archive.read(f"CraftGlance/{name}"), data)

    def test_write_failure_mid_build_keeps_previous_release(self):
        write = ZipFile.write

        def fail_on_panel(archive, file, entry):
            if file.name == "Panel.lua":
                self.assertEqual(len(archive.namelist()), 3)
                raise OSError("simulated write failure")
            write(archive, file, entry)

        with patch.object(ZipFile, "write", fail_on_panel):
            with self.assertRaisesRegex(OSError, "simulated write failure"):
                self.build()
        self.assert_previous_release_preserved()

    def test_valid_zip_with_wrong_content_keeps_previous_release(self):
        write = ZipFile.write

        def alter_license(archive, file, entry):
            if file.name == "LICENSE":
                archive.writestr(entry, b"wrong contents")
            else:
                write(archive, file, entry)

        with patch.object(ZipFile, "write", alter_license):
            with self.assertRaisesRegex(ValueError, "CraftGlance/LICENSE"):
                self.build()
        self.assert_previous_release_preserved()


if __name__ == "__main__":
    unittest.main()
