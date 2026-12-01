#!/usr/bin/env python3

"""One sample through both transclude tools: the vim plugin and the Pandoc filter.

The vim plugin expands ![](#id) and ![](path#id) when text is yanked, by
running the Pandoc filter on each reference; the filter expands them in
Pandoc's output. Both must give the same text, so the yanked sample and the
filtered sample are rendered to HTML and compared. Both must also warn about
the same unresolved references.
"""

from __future__ import annotations

import json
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

Same file: ![](#here) and again ![](#here).
Other file: ![](../notes.md#battery).
Same folder: ![](deep.md#deep).
Space in path: ![](../my%20dir/spaced.md#sp).
Absolute: ![](ABS/notes.md#battery).
Duplicate id: ![](#twice).
Attributes on the span: ![](../notes.md#classed).
Empty link stays: [](#here).
Labelled link stays: [see](../notes.md#battery).
Image with alt stays: ![alt](#here).
Picture stays: ![](pic.svg#layer).
Missing file stays: ![](missing.md#x).
Missing id stays: ![](../notes.md#nope) and ![](#nope).

Div from another file:

![](../notes.md#tip)

Section from another file:

![](../notes.md#care)

::: {#box}
Boxed text.
:::

![](#box)

Span in a paragraph of its own:

![](#here)

Block inside a line stays: ![](#box) here.
Block on a line of a longer paragraph stays:
![](#box)
"""

NOTES = """\
[Battery lasts **6 hours**.]{#battery}

[Classed text.]{#classed .note}

::: {.note #tip}
Charge to **80%**.

::: inner
- one
- two
:::

After the inner div.
:::

# Battery

## Care {#care}

Keep it cool.

```
## Not a heading {#care}
:::
```

### Deep care

Avoid heat.

## Other

Not in the section.
"""

DEEP = "[Deep [link](http://example.com) text.]{#deep}\n"
SPACED = "[Spaced text.]{#sp}\n"

YANK = """\
set filetype=markdown
normal! ggVGy
call writefile(getreg('"', 1, 1), 'yanked.md')
call writefile(g:mdtransclude_warnings, 'warnings.txt')
qa!
"""

WARNINGS = [
    "transclude: cannot read missing.md",
    "transclude: no target #nope in ../notes.md",
    "transclude: no target #nope in this file",
    "transclude: #box in this file is a block, the reference needs its own paragraph",
    "transclude: #box in this file is a block, the reference needs its own paragraph",
]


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
        cls.vim_warnings = (cls.sub / "warnings.txt").read_text().splitlines()
        cls.vim_html = cls.pandoc("yanked.md").stdout
        filtered = cls.pandoc("main.md", "--lua-filter", str(FILTER))
        cls.filter_html = filtered.stdout
        cls.filter_stderr = filtered.stderr

    @classmethod
    def tearDownClass(cls) -> None:
        cls.tmp.cleanup()

    @classmethod
    def pandoc(cls, *args: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["pandoc", "-f", "markdown", "-t", "html", "--wrap=none", *args],
            cwd=cls.sub, check=True, timeout=30,
            stdin=subprocess.DEVNULL, capture_output=True, text=True,
        )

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

    def test_expands_blocks(self) -> None:
        html = self.filter_html
        self.assertIn("<p>Charge to <strong>80%</strong>.</p>", html)
        self.assertIn("<li>two</li>", html)
        self.assertIn("<p>After the inner div.</p>", html)
        self.assertIn("<p>Keep it cool.</p>", html)
        self.assertIn("## Not a heading {#care}", html)
        self.assertIn("Deep care</h3>", html)
        self.assertIn("<p>Avoid heat.</p>", html)
        self.assertNotIn("Care</h2>", html)
        self.assertNotIn("Not in the section.", html)
        self.assertEqual(html.count("<p>Boxed text.</p>"), 2)
        self.assertIn("<p>Span in a paragraph of its own:</p>\n<p>Local text.</p>", html)
        self.assertEqual(html.count('src="#box"'), 2)

    def test_leaves_alone(self) -> None:
        html = self.filter_html
        self.assertIn('Empty link stays: <a href="#here"></a>.', html)
        self.assertIn('<a href="../notes.md#battery">see</a>', html)
        self.assertIn('<img src="#here" alt="alt" />', html)
        self.assertIn('src="pic.svg#layer"', html)
        self.assertIn('src="missing.md#x"', html)
        self.assertIn('src="../notes.md#nope"', html)
        self.assertIn('src="#nope"', html)

    def test_yank_keeps_unknown_references_as_typed(self) -> None:
        self.assertIn("Picture stays: ![](pic.svg#layer).", self.yanked)
        self.assertIn("Missing file stays: ![](missing.md#x).", self.yanked)
        self.assertIn("Missing id stays: ![](../notes.md#nope) and ![](#nope).", self.yanked)

    def test_vim_warns(self) -> None:
        self.assertEqual(self.vim_warnings, WARNINGS)

    def test_pandoc_warns(self) -> None:
        lines = [line for line in self.filter_stderr.splitlines() if "transclude:" in line]
        self.assertEqual(len(lines), len(WARNINGS), self.filter_stderr)
        for warning, line in zip(WARNINGS, lines):
            self.assertIn(warning, line)

    def test_pandoc_fail_if_warnings(self) -> None:
        done = subprocess.run(
            ["pandoc", "-f", "markdown", "-t", "html", "--fail-if-warnings",
             "--lua-filter", str(FILTER), "main.md"],
            cwd=self.sub, timeout=30,
            stdin=subprocess.DEVNULL, capture_output=True, text=True,
        )
        self.assertNotEqual(done.returncode, 0)


NOTE = """\
# Doc

[Battery lasts **6 hours**.]{#battery}

::: {.note #5}
Charge to 80%.

- one
- two
:::

## Care {#care}

Keep it cool.

## Auto heading

First line of a paragraph
second line of it.
Next block.
"""


@unittest.skipUnless(shutil.which("vim") and shutil.which("pandoc"), "needs vim and pandoc")
class MdTranscludeEditTest(unittest.TestCase):
    """Create an id for a selection; pick a target and insert it."""

    def vim(self, text: str, *commands: str) -> dict:
        """Runs commands on a buffer holding text. Returns the buffer lines, the
        unnamed register, the plugin's last message and the cursor."""
        script = [
            "set filetype=markdown",
            "let g:mdtransclude_message = ''",
            *commands,
            "call writefile([json_encode(#{lines: getline(1, '$'), reg: getreg('\"'),"
            " regtype: getregtype('\"'), msg: g:mdtransclude_message,"
            " cursor: [line('.'), col('.')], rows: get(g:, 'rows', [])})], 'out.json')",
            "qa!",
        ]
        with tempfile.TemporaryDirectory(prefix="md-transclude-test.") as tmp:
            (Path(tmp) / "note.md").write_text(text)
            (Path(tmp) / "run.vim").write_text("\n".join(script) + "\n")
            subprocess.run(
                ["vim", "-N", "-u", "NONE", "-i", "NONE", "-Es", "-S", str(PLUGIN),
                 "-S", "run.vim", "note.md"],
                cwd=tmp, check=True, timeout=30,
                stdin=subprocess.DEVNULL, capture_output=True,
            )
            return json.loads((Path(tmp) / "out.json").read_text())

    def test_create_span(self) -> None:
        got = self.vim(
            "Alpha beta gamma.\n",
            'execute "normal! 1Gwve\\<Esc>"',
            "call MdTranscludeCreate('v')",
        )
        self.assertEqual(got["lines"], ["Alpha [beta]{#1} gamma."])
        self.assertEqual(got["reg"], "![](#1)")
        self.assertEqual(got["regtype"], "v")
        self.assertEqual(got["msg"], "transclude: created #1")

    def test_create_from_a_block_selection(self) -> None:
        got = self.vim(
            "Alpha beta gamma.\n",
            'execute "normal! 1Gw\\<C-v>e\\<Esc>"',
            "call MdTranscludeCreate(visualmode())",
        )
        self.assertEqual(got["lines"], ["Alpha [beta]{#1} gamma."])
        self.assertEqual(got["regtype"], "v")
        got = self.vim(
            "One.\nTwo.\n",
            'execute "normal! 1Gl\\<C-v>j\\<Esc>"',
            "call MdTranscludeCreate(visualmode())",
        )
        self.assertEqual(got["lines"], ["::: {#1}", "One.", "Two.", ":::"])

    def test_create_span_multibyte_and_to_line_end(self) -> None:
        got = self.vim(
            "Café olé\n",
            'execute "normal! 1Gwv$\\<Esc>"',
            "call MdTranscludeCreate('v')",
        )
        self.assertEqual(got["lines"], ["Café [olé]{#1}"])

    def test_create_span_over_two_lines(self) -> None:
        got = self.vim(
            "One two\nthree four\n",
            'execute "normal! 1Gwvje\\<Esc>"',
            "call MdTranscludeCreate('v')",
        )
        self.assertEqual(got["lines"], ["One [two", "three four]{#1}"])

    def test_create_span_refuses_a_blank_line(self) -> None:
        got = self.vim(
            "One\n\nTwo\n",
            'execute "normal! 1GvG$\\<Esc>"',
            "call MdTranscludeCreate('v')",
        )
        self.assertEqual(got["lines"], ["One", "", "Two"])
        self.assertIn("blank line", got["msg"])

    def test_next_id_is_highest_number_plus_one(self) -> None:
        got = self.vim(
            NOTE,
            'execute "normal! Gv$\\<Esc>"',
            "call MdTranscludeCreate('v')",
        )
        self.assertEqual(got["lines"][-1], "[Next block.]{#6}")
        self.assertEqual(got["reg"], "![](#6)")

    def test_create_div_adds_blank_lines_where_needed(self) -> None:
        got = self.vim(
            "Above.\nOne.\nTwo.\nBelow.\n",
            'execute "normal! 2GVj\\<Esc>"',
            "call MdTranscludeCreate('V')",
        )
        self.assertEqual(
            got["lines"],
            ["Above.", "", "::: {#1}", "One.", "Two.", ":::", "", "Below."],
        )
        self.assertEqual(got["reg"], "![](#1)\n")
        self.assertEqual(got["regtype"], "V")

    def test_create_div_keeps_existing_blank_lines(self) -> None:
        got = self.vim(
            "Above.\n\nOne.\n\nBelow.\n",
            'execute "normal! 3GV\\<Esc>"',
            "call MdTranscludeCreate('V')",
        )
        self.assertEqual(
            got["lines"],
            ["Above.", "", "::: {#1}", "One.", ":::", "", "Below."],
        )

    def test_create_command_takes_a_range(self) -> None:
        got = self.vim("One.\nTwo.\n", "1,2MdTranscludeCreate")
        self.assertEqual(got["lines"], ["::: {#1}", "One.", "Two.", ":::"])

    def test_create_reuses_the_id_of_a_span(self) -> None:
        for keys in ("3Glvt]", "3Gv$"):
            with self.subTest(keys=keys):
                got = self.vim(
                    NOTE,
                    f'execute "normal! {keys}\\<Esc>"',
                    "call MdTranscludeCreate('v')",
                )
                self.assertEqual(got["lines"], NOTE.splitlines())
                self.assertEqual(got["reg"], "![](#battery)")
                self.assertEqual(got["msg"], "transclude: already #battery")

    def test_create_reuses_the_id_of_a_div(self) -> None:
        for keys in ("5GV5j", "6GV3j"):
            with self.subTest(keys=keys):
                got = self.vim(
                    NOTE,
                    f'execute "normal! {keys}\\<Esc>"',
                    "call MdTranscludeCreate('V')",
                )
                self.assertEqual(got["lines"], NOTE.splitlines())
                self.assertEqual(got["reg"], "![](#5)\n")
                self.assertEqual(got["msg"], "transclude: already #5")

    def test_rows_list_written_ids_only(self) -> None:
        got = self.vim(NOTE, "let g:rows = MdTranscludeRows()")
        self.assertEqual(
            got["rows"],
            [
                "#battery  span  Battery lasts 6 hours.",
                "#5        div   Charge to 80%. - one - two",
                "#care     head  Care: Keep it cool.",
            ],
        )

    def test_pick_span_inserts_reference_at_cursor(self) -> None:
        got = self.vim(
            "Note: and more.\n\n[Six hours.]{#b}\n",
            "call MdTranscludePick('', '#b  span  Six hours.', [1, 7, 0])",
        )
        self.assertEqual(got["lines"][0], "Note: ![](#b)and more.")
        self.assertEqual(got["cursor"], [1, 13])

    def test_pick_span_ctrl_t_inserts_text(self) -> None:
        got = self.vim(
            "Note: \n\n[Six **hours**.]{#b}\n",
            "call MdTranscludePick('ctrl-t', '#b  span  Six hours.', [1, 7, 0])",
        )
        self.assertEqual(got["lines"][0], "Note: Six **hours**.")

    def test_pick_block_goes_below_the_paragraph(self) -> None:
        got = self.vim(
            NOTE,
            "call MdTranscludePick('', '#5  div   Charge', [18, 4, 0])",
        )
        self.assertEqual(
            got["lines"][17:],
            ["First line of a paragraph", "second line of it.", "Next block.", "", "![](#5)"],
        )
        self.assertEqual(got["cursor"], [22, 1])

    def test_pick_block_on_a_blank_line(self) -> None:
        got = self.vim(
            "Above.\n\nBelow.\n\n::: {#1}\nBoxed.\n:::\n",
            "call MdTranscludePick('', '#1  div   Boxed.', [2, 1, 0])",
        )
        self.assertEqual(got["lines"][:5], ["Above.", "", "![](#1)", "", "Below."])

    def test_pick_block_ctrl_t_inserts_its_text(self) -> None:
        got = self.vim(
            NOTE,
            "call MdTranscludePick('ctrl-t', '#care  head  Care', [20, 1, 0])",
        )
        self.assertEqual(got["lines"][19:], ["Next block.", "", "Keep it cool."])


if __name__ == "__main__":
    unittest.main()
