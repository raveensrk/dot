"""`ge` in a Markdown buffer opens the link under the cursor (ftplugin/markdown.vim).

Runs Vim with the repo's vimrc on invented notes. The timeout is part of the
test: vim-markdown's own `ge` loops forever on a [text][id] link.
"""

import os
import shutil
import subprocess
import tempfile
import unittest

VIMRC = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "config", "vimrc")
PLUGIN = os.path.expanduser("~/.vim/bundle/vim-markdown/ftplugin/markdown.vim")

PAGE = """# Page

1. [Plain](plain.md)
2. [Spaces](my note.md)
3. [Encoded](my%20note.md)
4. [Footer][F1]
5. [Footer spaces][f2]
6. [Footer angle][F3]
7. [Heading][F4]
8. [Undefined][nope]
9. [F1][] and [Second][F2]
10. [100%25 sure](100%25.md)

[F1]: plain.md
[F2]: my%20note.md
[F3]: <my note.md>
[F4]: plain.md#a-heading "Title"
"""


@unittest.skipUnless(shutil.which("vim") and os.path.isfile(PLUGIN), "needs vim and vim-markdown")
class FollowLink(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        for name, text in (("page.md", PAGE), ("plain.md", "plain\n"), ("my note.md", "note\n"), ("100%25.md", "raw\n")):
            with open(os.path.join(self.tmp, name), "w") as fh:
                fh.write(text)

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def follow(self, needle):
        """The file `ge` leaves Vim in, with the cursor on NEEDLE."""
        out = os.path.join(self.tmp, "out")
        script = os.path.join(self.tmp, "go.vim")
        with open(script, "w") as fh:
            fh.write(f"call search('\\V{needle}', 'cw')\nsilent! normal ge\n"
                     f"call writefile([expand('%:t')], '{out}')\nqa!\n")
        subprocess.run(["vim", "-u", VIMRC, "-i", "NONE", "-n", "-R", "--not-a-term", "-S", script, "page.md"],
                       cwd=self.tmp, stdin=subprocess.DEVNULL, capture_output=True, timeout=4)
        with open(out) as fh:
            return fh.read().strip()

    def test_ge_opens_the_link(self):
        for needle, want in (
                ("Plain", "plain.md"), ("Spaces](", "my note.md"), ("Encoded", "my note.md"),
                ("my%20note.md)", "my note.md"), ("Footer][", "plain.md"), ("Footer spaces", "my note.md"),
                ("Footer angle", "my note.md"), ("Heading][", "plain.md"), ("F1][]", "plain.md"),
                ("Second][", "my note.md"), ("[F2]: ", "my note.md"), ("<my note", "my note.md"),
                ("100%25 sure", "100%25.md"), ("Undefined", "page.md")):
            with self.subTest(needle=needle):
                self.assertEqual(self.follow(needle), want)


if __name__ == "__main__":
    unittest.main()
