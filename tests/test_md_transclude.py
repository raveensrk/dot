#!/usr/bin/env python3

"""One sample through both transclude tools: the vim plugin and the Pandoc filter.

The vim plugin expands [](#id) and [](path#id) when text is yanked; the Pandoc
filter expands them in the output. Both must give the same text, so the yanked
sample and the filtered sample are rendered to HTML and compared.
"""

from __future__ import annotations

import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
PLUGIN = ROOT / "config" / "vim" / "plugin" / "md_transclude.vim"
FILTER = ROOT / "config" / "pandoc" / "filters" / "transclude.lua"

MAIN = """\
[Local text.]{#here}

[First wins.]{#twice} [Second loses.]{#twice}

Same file: [](#here) and again [](#here).
Other file: [](../notes.md#battery).
Same folder: [](deep.md#deep).
Space in path: [](../my%20dir/spaced.md#sp).
Absolute: [](ABS/notes.md#battery).
Duplicate id: [](#twice).
Attributes on the span: [](../notes.md#classed).
Labelled link stays: [see](../notes.md#battery).
Missing file stays: [](missing.md#x).
Missing id stays: [](../notes.md#nope) and [](#nope).
"""

NOTES = """\
[Battery lasts **6 hours**.]{#battery}

[Classed text.]{#classed .note}
"""

DEEP = "[Deep [link](http://example.com) text.]{#deep}\n"
SPACED = "[Spaced text.]{#sp}\n"

YANK = """\
set filetype=markdown
normal! ggVGy
call writefile(getreg('"', 1, 1), 'yanked.md')
qa!
"""


@unittest.skipUnless(shutil.which("vim") and shutil.which("pandoc"), "needs vim and pandoc")
class MdTranscludeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmp = tempfile.TemporaryDirectory(prefix="md-transclude-test.")
        root = Path(cls.tmp.name).resolve()
        cls.sub = root / "sub"
        cls.sub.mkdir()
        (root / "my dir").mkdir()
        (root / "notes.md").write_text(NOTES)
        (root / "my dir" / "spaced.md").write_text(SPACED)
        (cls.sub / "deep.md").write_text(DEEP)
        (cls.sub / "main.md").write_text(MAIN.replace("ABS", str(root)))
        (cls.sub / "yank.vim").write_text(YANK)
        subprocess.run(
            ["vim", "-N", "-u", "NONE", "-i", "NONE", "-Es", "-S", str(PLUGIN),
             "-S", "yank.vim", "main.md"],
            cwd=cls.sub, check=True, timeout=30,
            stdin=subprocess.DEVNULL, capture_output=True,
        )
        cls.yanked = (cls.sub / "yanked.md").read_text()
        cls.vim_html = cls.pandoc("yanked.md")
        cls.filter_html = cls.pandoc("main.md", "--lua-filter", str(FILTER))

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmp.cleanup()

    @classmethod
    def pandoc(cls, *args: str) -> str:
        done = subprocess.run(
            ["pandoc", "-f", "markdown", "-t", "html", "--wrap=none", *args],
            cwd=cls.sub, check=True, timeout=30,
            stdin=subprocess.DEVNULL, capture_output=True, text=True,
        )
        return done.stdout

    def test_vim_and_pandoc_agree(self) -> None:
        self.assertEqual(self.vim_html, self.filter_html)

    def test_expands(self) -> None:
        html = self.filter_html
        self.assertIn("Same file: Local text. and again Local text.", html)
        self.assertIn("Other file: Battery lasts <strong>6 hours</strong>.", html)
        self.assertIn('Same folder: Deep <a href="http://example.com">link</a> text.', html)
        self.assertIn("Space in path: Spaced text.", html)
        self.assertIn("Absolute: Battery lasts <strong>6 hours</strong>.", html)
        self.assertIn("Duplicate id: First wins.", html)
        self.assertIn("Attributes on the span: Classed text.", html)

    def test_leaves_alone(self) -> None:
        html = self.filter_html
        self.assertIn('<a href="../notes.md#battery">see</a>', html)
        self.assertIn('<a href="missing.md#x"></a>', html)
        self.assertIn('<a href="../notes.md#nope"></a>', html)
        self.assertIn('<a href="#nope"></a>', html)

    def test_yank_keeps_unknown_references_as_typed(self) -> None:
        self.assertIn("Missing file stays: [](missing.md#x).", self.yanked)
        self.assertIn("Missing id stays: [](../notes.md#nope) and [](#nope).", self.yanked)


if __name__ == "__main__":
    unittest.main()
