// Command install_apps builds and installs every app from ~/repos, with live
// progress like brew upgrade. It is started by
// ~/dot/script/install_all_my_apps_from_repos.sh through go run.
package main

import (
	"bufio"
	"bytes"
	"fmt"
	"io"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/vbauerster/mpb/v8"
	"github.com/vbauerster/mpb/v8/decor"
	"golang.org/x/term"
)

const prog = "install_all_my_apps_from_repos.sh"

const shortHelp = `Usage: install_all_my_apps_from_repos.sh [--apply] [--force] [--jobs N] [REPO...]
Build and install every app from ~/repos, with live progress.
  REPO     only these repos (names under ~/repos, or GROUP/NAME for a repo
           in a plain folder such as my_diary/); default: every repo with
           an executable install.sh or install.py at its top folder, and
           every one a level down in a folder of ~/repos that is not a repo
  --force  rebuild even when the last commit did not change
  --apply  build and install; without it, a dry run: print each repo and
           whether it would build, then stop (--list is the same)
  --jobs N build N repos at once (default 4; each build uses several cores)
Example: install_all_my_apps_from_repos.sh --apply bookmark2
`

const longHelp = shortHelp + `
For each repo it builds the last commit, never uncommitted edits: a git
worktree in ~/.cache/install_all_my_apps/src/<repo> is moved to HEAD and
cleaned (ignored build caches such as target/ and node_modules/ stay), then
"./install.sh --apply" or "./install.py --apply" runs there. An installer
does a dry run unless given --apply; with it, it builds and installs with no
tests and prints one "installed: PATH" line per app (rules/macos.md in
agent1). An installer with the line "# install-in-place" runs in the repo
itself instead, uncommitted edits included, for one that saves its own path
in config. Only the repo's top folder is checked, and the file needs its exec
bit. A repo with both installers fails: keep one. A repo whose HEAD tree
matches its last good install is skipped.

Progress: in a terminal, one live line per repo being built (spinner, step,
time so far) and a bar of repos done out of total. Repos that are up to date
show as one line. Anywhere else (a file, a pipe, an agent) it prints plain
lines, one per event. A failed repo shows red at once; the end shows its log
path and the last 20 lines of its build.

An installed .app that is running is quit and opened again, so the new build
is live. A failed repo does not stop the others. No git hook builds apps;
this program is the way.

Files: ~/.cache/install_all_my_apps/{src,logs,state}/<repo>
Env:   REPOS_DIR overrides ~/repos.
Exit:  0 all built or skipped, 1 a repo failed, 2 usage error.
`

var (
	reposDir string
	home     string
)

// result of one repo's build.
type result struct {
	name     string
	ok       bool
	log      string
	tailFrom int // first log line of the installer's own output
	took     time.Duration
	note     []string
}

func main() {
	os.Exit(run(os.Args[1:]))
}

func run(args []string) int {
	if len(args) > 0 {
		switch args[0] {
		case "-h", "--help":
			fmt.Print(shortHelp)
			return 0
		case "help":
			fmt.Print(longHelp)
			return 0
		}
	}
	force, list, jobs := false, true, 4
	var names []string
	for i := 0; i < len(args); i++ {
		switch a := args[i]; {
		case a == "--force":
			force = true
		case a == "--apply":
			list = false
		case a == "--list":
			list = true
		case a == "--jobs":
			n := -1
			if i+1 < len(args) {
				i++
				n, _ = strconv.Atoi(args[i])
			}
			if n < 1 {
				fmt.Fprintf(os.Stderr, "%s: --jobs needs a whole number above 0\n", prog)
				return 2
			}
			jobs = n
		case strings.HasPrefix(a, "-"):
			fmt.Fprintf(os.Stderr, "%s: unknown option %s\n", prog, a)
			fmt.Fprint(os.Stderr, shortHelp)
			return 2
		default:
			names = append(names, a)
		}
	}

	reposDir = os.Getenv("REPOS_DIR")
	if reposDir == "" {
		reposDir = filepath.Join(os.Getenv("HOME"), "repos")
	}
	home = filepath.Join(os.Getenv("HOME"), ".cache", "install_all_my_apps")
	for _, d := range []string{"src", "logs", "state"} {
		if err := os.MkdirAll(filepath.Join(home, d), 0o755); err != nil {
			fmt.Fprintf(os.Stderr, "%s: %v\n", prog, err)
			return 1
		}
	}
	if len(names) == 0 {
		names = discover()
	}

	tty := term.IsTerminal(int(os.Stdout.Fd()))
	c := colors{on: tty}
	var todo, upToDate []string
	failed := 0
	for _, name := range names {
		repo := filepath.Join(reposDir, name)
		inst := installer(repo)
		isRepo := isDir(filepath.Join(repo, ".git"))
		switch {
		case inst == "" && isRepo && hasInstallerFile(repo):
			for _, f := range []string{"install.sh", "install.py"} {
				if isFile(filepath.Join(repo, f)) {
					fmt.Printf("%s: %s is not executable, skipped (chmod +x %s)\n", name, f, f)
				}
			}
			continue
		case inst == "" || !isRepo:
			fmt.Printf("%s: no executable install.sh or install.py, skipped\n", name)
			continue
		case inst == "both":
			msg := name + ": FAILED: has both install.sh and install.py; keep one"
			os.WriteFile(logPath(name), []byte(msg+"\n"), 0o644)
			fmt.Println(c.red(msg))
			failed++
			continue
		}
		tree, err := git(repo, "rev-parse", "HEAD^{tree}")
		if err != nil {
			fmt.Printf("%s: no commit, skipped\n", name)
			continue
		}
		last, _ := os.ReadFile(statePath(name))
		if !force && tree == strings.TrimSpace(string(last)) {
			upToDate = append(upToDate, name)
			continue
		}
		if list {
			short, _ := git(repo, "rev-parse", "--short", "HEAD")
			fmt.Printf("%s: would build %s\n", name, short)
			continue
		}
		todo = append(todo, name)
	}
	if len(upToDate) > 0 {
		fmt.Println(c.green(fmt.Sprintf("✓ %d up to date: %s", len(upToDate), strings.Join(upToDate, ", "))))
	}
	if list {
		fmt.Println("\ndry run: nothing built. Run with --apply to build and install.")
		return 0
	}

	results := build(todo, jobs, tty, c)

	built := 0
	var bad []result
	for _, r := range results {
		if r.ok {
			built++
		} else {
			bad = append(bad, r)
		}
	}
	for _, r := range results {
		for _, n := range r.note {
			fmt.Printf("%s: %s\n", r.name, n)
		}
	}
	fmt.Printf("\nbuilt %d, up to date %d, failed %d\n", built, len(upToDate), len(bad)+failed)
	if len(bad) > 0 {
		fmt.Println("\nFailed:")
	}
	for _, r := range bad {
		fmt.Println(c.red("✗ " + r.name + "  " + r.log))
		for _, l := range tailLines(r.log, r.tailFrom, 20) {
			fmt.Println("    " + l)
		}
	}
	if len(bad)+failed > 0 {
		return 1
	}
	return 0
}

// build runs up to jobs repos at once and shows their progress.
func build(todo []string, jobs int, tty bool, c colors) []result {
	if len(todo) == 0 {
		return nil
	}
	var p *mpb.Progress
	var total *mpb.Bar
	if tty {
		p = mpb.New(mpb.WithRefreshRate(120 * time.Millisecond))
		total = p.New(int64(len(todo)),
			mpb.BarStyle().Lbound("[").Filler("=").Tip(">").Padding(" ").Rbound("]"),
			mpb.BarWidth(20),
			mpb.BarPriority(math.MaxInt),
			mpb.AppendDecorators(decor.Any(func(s decor.Statistics) string {
				return fmt.Sprintf("%d/%d repos", s.Current, s.Total)
			})))
	}
	width := 0
	for _, n := range todo {
		width = max(width, len(n))
	}

	results := make([]result, len(todo))
	sem := make(chan struct{}, jobs)
	var wg sync.WaitGroup
	for i, name := range todo {
		wg.Add(1)
		sem <- struct{}{}
		go func() {
			defer wg.Done()
			defer func() { <-sem }()
			st := &status{name: name, step: "checking", start: time.Now()}
			var bar *mpb.Bar
			if tty {
				bar = p.New(1, mpb.NopStyle(), mpb.BarPriority(i),
					mpb.PrependDecorators(decor.Any(st.line(width, c))))
			}
			setStep := func(s string) {
				st.set(s)
				if !tty {
					fmt.Printf("%s: %s\n", name, s)
				}
			}
			r := one(name, setStep)
			r.took = time.Since(st.start)
			st.finish(r.ok)
			if tty {
				bar.SetTotal(-1, true)
				total.Increment()
			} else if r.ok {
				fmt.Printf("%s: done %s\n", name, clock(r.took))
			} else {
				fmt.Printf("%s: failed %s (log: %s)\n", name, clock(r.took), r.log)
			}
			results[i] = r
		}()
	}
	wg.Wait()
	if tty {
		p.Wait()
	}
	return results
}

// status is one repo's live line.
type status struct {
	mu    sync.Mutex
	name  string
	step  string
	start time.Time
	end   time.Time
	ok    bool
	done  bool
}

func (s *status) set(step string) { s.mu.Lock(); s.step = step; s.mu.Unlock() }

func (s *status) finish(ok bool) {
	s.mu.Lock()
	s.done, s.ok, s.end = true, ok, time.Now()
	s.mu.Unlock()
}

func (s *status) line(width int, c colors) decor.DecorFunc {
	frames := []string{"⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"}
	n := 0
	return func(decor.Statistics) string {
		s.mu.Lock()
		defer s.mu.Unlock()
		name := fmt.Sprintf("%-*s", width, s.name)
		switch {
		case s.done && s.ok:
			return c.green(fmt.Sprintf("✓ %s  %-13s %s", name, "done", clock(s.end.Sub(s.start))))
		case s.done:
			return c.red(fmt.Sprintf("✗ %s  %-13s %s", name, "failed", clock(s.end.Sub(s.start))))
		}
		n++
		return fmt.Sprintf("%s %s  %-13s %s", frames[n%len(frames)], name, s.step, c.gray(clock(time.Since(s.start))))
	}
}

// one builds and installs one repo. step reports each step as it starts.
func one(name string, step func(string)) result {
	repo := filepath.Join(reposDir, name)
	inst := installer(repo)
	src := filepath.Join(home, "src", key(name))
	log := logPath(name)
	r := result{name: name, log: log}
	head, _ := git(repo, "rev-parse", "HEAD")
	tree, _ := git(repo, "rev-parse", "HEAD^{tree}")

	step("updating code")
	lf, err := os.Create(log)
	if err != nil {
		r.note = append(r.note, err.Error())
		return r
	}
	inPlace := fileHasLine(filepath.Join(repo, inst), "# install-in-place")
	if inPlace {
		src = repo
	} else if err := prepare(repo, src, head, lf); err != nil {
		fmt.Fprintf(lf, "could not prepare the clean copy: %v\n", err)
		lf.Close()
		return r
	}
	lf.Close()
	r.tailFrom = countLines(log)

	step("building")
	lf, _ = os.OpenFile(log, os.O_APPEND|os.O_WRONLY, 0o644)
	cmd := exec.Command("./"+inst, "--apply")
	cmd.Dir, cmd.Stdout, cmd.Stderr, cmd.Stdin = src, lf, lf, nil
	err = cmd.Run()
	lf.Close()
	if err != nil {
		return r
	}
	os.WriteFile(statePath(name), []byte(tree+"\n"), 0o644)
	r.ok = true

	for _, app := range installed(log) {
		r.note = append(r.note, "installed "+app)
		if !strings.HasSuffix(app, ".app") {
			continue
		}
		step("relaunching")
		if ran, quit := quitApp(app); ran {
			if !quit {
				r.note = append(r.note, app+" did not quit; reopen it by hand")
			} else if exec.Command("open", app).Run() == nil {
				r.note = append(r.note, "reopened "+filepath.Base(app))
			}
		}
	}
	return r
}

// prepare moves the clean worktree at src to head and fills its submodules.
func prepare(repo, src, head string, log io.Writer) error {
	run := func(dir string, args ...string) error {
		cmd := exec.Command("git", append([]string{"-C", dir}, args...)...)
		cmd.Stdout, cmd.Stderr = log, log
		return cmd.Run()
	}
	if _, err := os.Stat(filepath.Join(src, ".git")); err != nil {
		os.RemoveAll(src)
		run(repo, "worktree", "prune")
		if err := run(repo, "worktree", "add", "--detach", src, "HEAD"); err != nil {
			return err
		}
	}
	// Recursion is off: submodules are filled in by submodules below.
	if err := run(src, "-c", "submodule.recurse=false", "checkout", "--detach", "--force", head); err != nil {
		return err
	}
	if err := run(src, "-c", "submodule.recurse=false", "clean", "-ffd"); err != nil {
		return err
	}
	return submodules(repo, src)
}

// submodules fills src's submodule folders with the files at its commit's
// pointers, taken with git archive from the repo's own checked-out
// submodule. No clone, so no network, and a broken URL does not matter.
func submodules(repo, src string) error {
	if !isFile(filepath.Join(src, ".gitmodules")) {
		return nil
	}
	out, _ := git(src, "config", "-f", ".gitmodules", "--get-regexp", `^submodule\..*\.path$`)
	for _, l := range strings.Split(out, "\n") {
		f := strings.Fields(l)
		if len(f) != 2 {
			continue
		}
		path := f[1]
		ls, _ := git(src, "ls-tree", "HEAD", "--", path)
		lf := strings.Fields(ls)
		if len(lf) < 3 || lf[1] != "commit" {
			continue
		}
		sha := lf[2]
		dst := filepath.Join(src, path)
		os.RemoveAll(dst)
		os.MkdirAll(dst, 0o755)
		arch := exec.Command("git", "-C", filepath.Join(repo, path), "archive", sha)
		tar := exec.Command("tar", "-x", "-C", dst)
		pipe, _ := arch.StdoutPipe()
		tar.Stdin = pipe
		if err := tar.Start(); err != nil {
			return err
		}
		aerr := arch.Run()
		if terr := tar.Wait(); aerr != nil || terr != nil {
			return fmt.Errorf("submodule %s: commit %s is not in %s; run git submodule update there", path, sha, filepath.Join(repo, path))
		}
	}
	return nil
}

// quitApp quits a running app and waits for it to go. ran says whether it
// was running, quit whether it went.
func quitApp(app string) (ran, quit bool) {
	exe := "^" + regexp.QuoteMeta(app+"/Contents/MacOS/")
	running := func() bool { return exec.Command("pgrep", "-f", exe).Run() == nil }
	if !running() {
		return false, false
	}
	exec.Command("osascript", "-e", fmt.Sprintf("tell application %q to quit", app)).Run()
	for range 20 {
		if !running() {
			return true, true
		}
		time.Sleep(500 * time.Millisecond)
	}
	return true, false
}

// discover lists every repo with an installer file, and every one a level
// down in a plain folder of repos.
func discover() []string {
	var names []string
	top, _ := os.ReadDir(reposDir)
	for _, d := range top {
		dir := filepath.Join(reposDir, d.Name())
		if !isDir(dir) {
			continue
		}
		if isDir(filepath.Join(dir, ".git")) {
			if hasInstallerFile(dir) {
				names = append(names, d.Name())
			}
			continue
		}
		sub, _ := os.ReadDir(dir)
		for _, e := range sub {
			sd := filepath.Join(dir, e.Name())
			if isDir(filepath.Join(sd, ".git")) && hasInstallerFile(sd) {
				names = append(names, d.Name()+"/"+e.Name())
			}
		}
	}
	sort.Strings(names)
	return names
}

func hasInstallerFile(dir string) bool {
	return isFile(filepath.Join(dir, "install.sh")) || isFile(filepath.Join(dir, "install.py"))
}

// installer returns install.sh or install.py when executable, "both" when
// both are, and "" when neither is.
func installer(dir string) string {
	sh, py := isExec(filepath.Join(dir, "install.sh")), isExec(filepath.Join(dir, "install.py"))
	switch {
	case sh && py:
		return "both"
	case sh:
		return "install.sh"
	case py:
		return "install.py"
	}
	return ""
}

func git(dir string, args ...string) (string, error) {
	out, err := exec.Command("git", append([]string{"-C", dir}, args...)...).Output()
	return strings.TrimSpace(string(out)), err
}

// key turns a name into one file name: my_diary/diet -> my_diary__diet.
func key(name string) string      { return strings.ReplaceAll(name, "/", "__") }
func logPath(name string) string   { return filepath.Join(home, "logs", key(name)+".log") }
func statePath(name string) string { return filepath.Join(home, "state", key(name)+".tree") }

func isDir(p string) bool  { st, err := os.Stat(p); return err == nil && st.IsDir() }
func isFile(p string) bool { st, err := os.Stat(p); return err == nil && st.Mode().IsRegular() }
func isExec(p string) bool {
	st, err := os.Stat(p)
	return err == nil && st.Mode().IsRegular() && st.Mode()&0o111 != 0
}

func fileHasLine(path, line string) bool {
	b, _ := os.ReadFile(path)
	for _, l := range strings.Split(string(b), "\n") {
		if l == line {
			return true
		}
	}
	return false
}

func countLines(path string) int {
	b, _ := os.ReadFile(path)
	return bytes.Count(b, []byte("\n"))
}

// tailLines returns the last n lines of path, from line from on.
func tailLines(path string, from, n int) []string {
	b, _ := os.ReadFile(path)
	lines := strings.Split(strings.TrimRight(string(b), "\n"), "\n")
	if from < len(lines) {
		lines = lines[from:]
	}
	return lines[max(0, len(lines)-n):]
}

// installed returns the paths of "installed: PATH" lines in the log.
func installed(log string) []string {
	f, err := os.Open(log)
	if err != nil {
		return nil
	}
	defer f.Close()
	var apps []string
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		if p, ok := strings.CutPrefix(sc.Text(), "installed: "); ok {
			apps = append(apps, p)
		}
	}
	return apps
}

func clock(d time.Duration) string {
	s := int(d.Seconds())
	return fmt.Sprintf("%d:%02d", s/60, s%60)
}

// colors paints text only when output is a terminal.
type colors struct{ on bool }

func (c colors) paint(code, s string) string {
	if !c.on {
		return s
	}
	return "\x1b[" + code + "m" + s + "\x1b[0m"
}
func (c colors) red(s string) string   { return c.paint("31", s) }
func (c colors) green(s string) string { return c.paint("32", s) }
func (c colors) gray(s string) string  { return c.paint("90", s) }
