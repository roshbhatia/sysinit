package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"sync"
	"time"
	"unicode"

	"github.com/charmbracelet/x/ansi"
)

type reviewMessage struct {
	Role string `json:"role"`
	Text string `json:"text"`
}

type reviewChanges struct {
	Source      string   `json:"source,omitempty"`
	Files       []string `json:"files,omitempty"`
	Diff        string   `json:"diff,omitempty"`
	Truncated   bool     `json:"truncated,omitempty"`
	Unavailable string   `json:"unavailable,omitempty"`
}

type reviewTest struct {
	Command  string `json:"command"`
	ExitCode int    `json:"exit_code"`
}

type sessionReview struct {
	Host                    string          `json:"host"`
	Harness                 string          `json:"harness"`
	SessionID               string          `json:"session_id,omitempty"`
	Title                   string          `json:"title"`
	Status                  string          `json:"status"`
	TurnStatus              string          `json:"turn_status,omitempty"`
	Source                  string          `json:"source,omitempty"`
	Messages                []reviewMessage `json:"messages"`
	MessagesTruncated       bool            `json:"messages_truncated,omitempty"`
	ConversationUnavailable string          `json:"conversation_unavailable,omitempty"`
	Checkout                string          `json:"checkout,omitempty"`
	Revision                string          `json:"revision,omitempty"`
	Environment             string          `json:"environment,omitempty"`
	ReceiptObservedAt       string          `json:"receipt_observed_at,omitempty"`
	WorkingTree             reviewChanges   `json:"working_tree"`
	Turn                    reviewChanges   `json:"turn"`
	TurnID                  string          `json:"turn_id,omitempty"`
	LinkedTurn              *reviewChanges  `json:"linked_turn,omitempty"`
	TestsSource             string          `json:"tests_source,omitempty"`
	Tests                   []reviewTest    `json:"tests"`
	TestsUnavailable        string          `json:"tests_unavailable,omitempty"`
}

const reviewPatchLimit = 32 * 1024
const reviewMessageLimit = 48 * 1024

func reviewText(text string) string {
	return strings.Map(func(r rune) rune {
		switch {
		case r == '\n' || r == '\t':
			return r
		case unicode.IsControl(r):
			return -1
		}
		return r
	}, ansi.Strip(text))
}

func limitReviewText(text string) (string, bool) {
	if len(text) <= reviewPatchLimit {
		return reviewText(text), false
	}
	return reviewText(strings.ToValidUTF8(text[:reviewPatchLimit], "")), true
}

// Capture actual test process exits. A shell expression with multiple commands has
// only one exit status, so it cannot establish the result of its individual tests.
var testInvocation = regexp.MustCompile(`^(go test|cargo test|npm test|pnpm test|yarn test|bun test|pytest|python3? -m pytest|nix flake check)( [[:alnum:]_./=:,@+*-]+)*$`)

func recordedTest(argv []string, exit *int) (reviewTest, bool) {
	if exit == nil || len(argv) == 0 {
		return reviewTest{}, false
	}
	cmd := strings.Join(argv, " ")
	shell := filepath.Base(argv[0])
	if (shell == "sh" || shell == "bash" || shell == "zsh") && len(argv) == 3 && (argv[1] == "-lc" || argv[1] == "-c") {
		cmd = strings.TrimSpace(argv[2])
	}
	if !testInvocation.MatchString(cmd) {
		return reviewTest{}, false
	}
	return reviewTest{Command: cmd, ExitCode: *exit}, true
}

func (c *conversation) readCodexReviewItem(raw json.RawMessage) {
	var item struct {
		Type, Status string
		Command      []string
		ExitCode     *int `json:"exit_code"`
		Changes      map[string]struct {
			Type        string
			UnifiedDiff string `json:"unified_diff"`
			MovePath    string `json:"move_path"`
		}
	}
	if json.Unmarshal(raw, &item) != nil {
		return
	}
	switch item.Type {
	case "CommandExecution":
		if result, ok := recordedTest(item.Command, item.ExitCode); ok {
			c.tests = append(c.tests, result)
		}
	case "FileChange":
		if item.Status != "completed" || len(item.Changes) == 0 {
			return
		}
		aggregate := c.turn.Source == "Codex turn diff"
		if !aggregate {
			c.turn.Source = "Codex recorded edits"
		}
		paths := make([]string, 0, len(item.Changes))
		for path := range item.Changes {
			paths = append(paths, path)
		}
		sort.Strings(paths)
		for _, path := range paths {
			change := item.Changes[path]
			label := clean(change.Type + " " + path)
			if change.MovePath != "" {
				label += " → " + clean(change.MovePath)
			}
			if !slices.Contains(c.turn.Files, label) {
				c.turn.Files = append(c.turn.Files, label)
			}
			if !aggregate && !c.turn.Truncated && change.UnifiedDiff != "" {
				c.turn.Diff, c.turn.Truncated = limitReviewText(c.turn.Diff + label + "\n" + change.UnifiedDiff + "\n")
			}
		}
	}
}

func claudeConversation(machine, id string) (conversation, error) {
	c := conversation{source: "Claude session file"}
	if !codexID.MatchString(id) {
		return c, errors.New("invalid Claude session ID")
	}
	const recent = `set -- "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1".jsonl
[ "$#" = 1 ] && [ -f "$1" ] && tail -c 2097152 "$1"`
	data, _, err := runAt(machine, "sh", "-c", recent, "sh", id)
	if err != nil {
		return c, err
	}
	for line := range bytes.SplitSeq(data, []byte("\n")) {
		var entry struct {
			Type, SessionID                        string
			IsSidechain, IsMeta, IsApiErrorMessage bool
			Message                                struct {
				Role    string
				Content json.RawMessage
			}
		}
		if json.Unmarshal(line, &entry) != nil || entry.IsSidechain || entry.IsMeta || entry.IsApiErrorMessage || (entry.SessionID != "" && entry.SessionID != id) {
			continue
		}
		if (entry.Type != "user" && entry.Type != "assistant") || entry.Type != entry.Message.Role {
			continue
		}
		addReviewContent(&c, entry.Type, entry.Message.Content)
	}
	if len(c.events) == 0 {
		return c, errors.New("no visible messages in Claude session file")
	}
	return c, nil
}

func addReviewContent(c *conversation, role string, content json.RawMessage) {
	label := "You"
	if role == "assistant" {
		label = "Agent"
	}
	var text string
	if json.Unmarshal(content, &text) == nil {
		c.add(label, text)
		return
	}
	var parts []struct{ Type, Text string }
	if json.Unmarshal(content, &parts) == nil {
		for _, p := range parts {
			if p.Type == "text" {
				c.add(label, p.Text)
			}
		}
	}
}

func piConversation(row centerRow) (conversation, error) {
	c := conversation{source: "Pi session file"}
	if !filepath.IsAbs(row.nativePath) || row.SessionID == "" {
		return c, errors.New("no Pi session file available")
	}
	// The final entry selects the current branch. A different branch in the
	// same JSONL file can contain a conversation that the user abandoned.
	const recent = `head -n 1 "$1" && tail -c 2097152 "$1"`
	data, _, err := runAt(row.Host, "sh", "-c", recent, "sh", row.nativePath)
	if err != nil {
		return c, err
	}
	header, rest, ok := bytes.Cut(data, []byte("\n"))
	var session struct{ Type, ID string }
	if !ok || json.Unmarshal(header, &session) != nil || session.Type != "session" || session.ID != row.SessionID {
		return c, errors.New("session ID in the Pi file differs from its index")
	}
	type entry struct {
		Type, ID, ParentID string
		Message            struct {
			Role    string
			Content json.RawMessage
		}
	}
	entries := map[string]entry{}
	var leaf string
	for line := range bytes.SplitSeq(rest, []byte("\n")) {
		var e entry
		if json.Unmarshal(line, &e) == nil && e.Type != "session" && e.ID != "" {
			entries[e.ID], leaf = e, e.ID
		}
	}
	var branch []entry
	for leaf != "" {
		e, ok := entries[leaf]
		if !ok {
			break
		}
		delete(entries, leaf)
		branch = append(branch, e)
		leaf = e.ParentID
	}
	for _, e := range slices.Backward(branch) {
		if e.Type != "message" || (e.Message.Role != "user" && e.Message.Role != "assistant") {
			continue
		}
		addReviewContent(&c, e.Message.Role, e.Message.Content)
	}
	if len(c.events) == 0 {
		return c, errors.New("no visible messages on the current Pi branch")
	}
	return c, nil
}

func reviewSession(row centerRow) (sessionReview, error) {
	return reviewSessionWith(row, func(r centerRow) (conversation, error) { return readConversation(r, conversation{}) })
}

func reviewSessionWith(row centerRow, reader func(centerRow) (conversation, error)) (sessionReview, error) {
	r := sessionReview{Host: row.Host, Harness: row.Agent, SessionID: row.SessionID,
		Checkout: row.checkout(), Title: clean(row.Title), Status: clean(row.Status), Messages: []reviewMessage{}, Tests: []reviewTest{}}
	if r.Host == "" || (row.SessionID == "" && !paneAddress.MatchString(row.Address) && row.source == nil) {
		return r, errors.New("session has no owner or readable identity")
	}
	if row.source != nil && row.source.Name == "hosted" {
		receipt, err := hostedReceiptFor(row)
		if err != nil {
			return r, err
		}
		r.Source = "Local hosted submission receipt"
		r.Status = "unknown"
		r.Checkout, r.Revision = receipt.Repository, receipt.Revision
		r.Environment = clean(receipt.Environment)
		if !receipt.Observed.IsZero() {
			r.ReceiptObservedAt = receipt.Observed.UTC().Format(time.RFC3339)
		}
		r.ConversationUnavailable = "Attach to read the conversation in the hosted service."
		r.Turn.Unavailable = "The hosted service owns this turn's changes."
		r.WorkingTree.Unavailable = "The receipt identifies the checkout at submission."
		r.TestsUnavailable = "The hosted service owns this turn's test results."
		return r, nil
	}
	var c conversation
	var conversationErr error
	var group sync.WaitGroup
	group.Go(func() {
		if row.Status == "offline" {
			conversationErr = errors.New("session owner is offline")
			return
		}
		c, conversationErr = reader(row)
	})
	group.Go(func() { r.readCheckout(row) })
	group.Wait()
	r.Source = c.source
	for _, event := range c.events {
		var role string
		switch event.role {
		case "You":
			role = "user"
		case "Agent":
			role = "assistant"
		case "Terminal":
			role = "terminal"
		case "Transcript":
			role = "transcript"
		default:
			continue
		}
		r.Messages = append(r.Messages, reviewMessage{role, reviewText(event.text)})
	}
	size, first := 0, len(r.Messages)
	for first > 0 && len(r.Messages)-first < 24 {
		n := len(r.Messages[first-1].Text)
		if first < len(r.Messages) && size+n > reviewMessageLimit {
			break
		}
		first--
		size += n
	}
	r.MessagesTruncated = first > 0
	r.Messages = r.Messages[first:]
	if conversationErr != nil {
		r.ConversationUnavailable = clean(conversationErr.Error())
	} else if len(r.Messages) == 0 {
		r.ConversationUnavailable = "No visible messages in the recent transcript."
	}
	r.TurnStatus, r.TurnID = clean(c.status), c.turnID
	if c.turn.Source != "" {
		r.Turn = c.turn
		if c.turn.Source == "Codex turn diff" && len(c.turn.Files) == 0 && c.turn.Diff != "" {
			r.Turn.Files, r.Turn.Unavailable = reviewPatchFiles(c.turn.Diff)
		}
		r.Turn.Diff, r.Turn.Truncated = limitReviewText(c.turn.Diff)
		r.Turn.Truncated = r.Turn.Truncated || c.turn.Truncated
	}
	if r.Turn.Source == "" && r.Turn.Unavailable == "" {
		r.Turn.Unavailable = "No change record for this turn."
	}
	r.Tests = append(r.Tests, c.tests...)
	if len(r.Tests) == 0 {
		r.TestsUnavailable = "No test process exit recorded for this turn."
	} else {
		r.TestsSource = "Codex session file"
	}
	return r, nil
}

// Aggregate patches may be the only path evidence in a rollout. Git's
// numstat mode reads the patch without applying it, including quoted paths.
func reviewPatchFiles(patch string) ([]string, string) {
	out, _, err := runWithInput(patch, "git", "-C", "/", "apply", "--numstat", "-z", "-")
	if err != nil {
		return nil, "File names unavailable from this patch."
	}
	var files []string
	for record := range strings.SplitSeq(strings.TrimSuffix(string(out), "\x00"), "\x00") {
		if fields := strings.SplitN(record, "\t", 3); len(fields) == 3 {
			files = append(files, clean(fields[2]))
		}
	}
	return files, ""
}

// Apply the output limit on the owner so a large patch need not traverse SSH.
// Drain the pipe to preserve Git's exit status even when showing only the start.
func reviewGit(host, dir string, args ...string) ([]byte, bool, error) {
	const git = `{ git --no-optional-locks -c core.fsmonitor=false -c core.quotePath=true -C "$@" 3>&- 2>/dev/null; printf '\nreview-git-exit=%s\n' "$?" >&3; } 3>&2 | { head -c 32769; cat >/dev/null; }`
	command := append([]string{"-c", git, "sh", dir}, args...)
	out, code, err := runAt(host, "sh", command...)
	if err != nil {
		return nil, false, err
	}
	if !strings.HasSuffix(code, "review-git-exit=0") {
		return nil, false, errors.New("could not read the Git checkout")
	}
	if len(out) > reviewPatchLimit {
		return out[:reviewPatchLimit], true, nil
	}
	return out, false, nil
}

var reviewTurnID = regexp.MustCompile(`^[[:xdigit:]]{16}$`)

func (r *sessionReview) readCheckout(row centerRow) {
	dir := r.Checkout
	if !filepath.IsAbs(dir) || row.source != nil || row.Status == "offline" || (row.Host != "local" && !row.remote) {
		r.WorkingTree.Unavailable = "No accessible checkout on this session owner."
		return
	}
	var group sync.WaitGroup
	group.Go(func() {
		rev, _, err := reviewGit(row.Host, dir, "rev-parse", "--verify", "HEAD")
		basis := strings.TrimSpace(string(rev))
		if err == nil {
			r.Revision = basis
		} else {
			// An unborn branch can already contain staged files. The empty
			// tree uses the repository's object format without writing it.
			empty, _, _ := reviewGit(row.Host, dir, "hash-object", "-t", "tree", "--stdin")
			basis = strings.TrimSpace(string(empty))
		}
		status, clipped, err := reviewGit(row.Host, dir, "status", "--short", "--untracked-files=normal", "--no-renames")
		if err != nil {
			r.WorkingTree.Unavailable = "Git could not read the working tree."
			return
		}
		w := reviewChanges{Source: "Current Git working tree", Truncated: clipped}
		for line := range strings.SplitSeq(strings.TrimSuffix(string(status), "\n"), "\n") {
			if line != "" {
				w.Files = append(w.Files, clean(line))
			}
		}
		if len(w.Files) > 0 {
			out, clipped, err := reviewGit(row.Host, dir, "diff", "--no-ext-diff", "--no-textconv", "--no-color", basis, "--")
			if err == nil {
				w.Diff = reviewText(string(out))
				w.Truncated = w.Truncated || clipped
			} else {
				w.Unavailable = "Git could not read the patch."
			}
		}
		r.WorkingTree = w
	})
	if strings.HasPrefix(row.Review, "review://") {
		group.Go(func() {
			linked := readLinkedTurn(row)
			r.LinkedTurn = &linked
		})
	}
	group.Wait()
}

// A review link identifies a pair of Git trees. Its hash does not identify
// a harness turn, and worktree-local refs may differ between linked checkouts.
func readLinkedTurn(row centerRow) reviewChanges {
	target, err := readAtJSON[struct{ Directory, Turn string }](row.Host, "agent-review-link", "--resolve", "--json", row.Review)
	if err != nil || !reviewTurnID.MatchString(target.Turn) || !filepath.IsAbs(target.Directory) {
		return reviewChanges{Unavailable: "Linked Git snapshot could not be resolved."}
	}
	if filepath.Clean(target.Directory) != filepath.Clean(row.checkout()) {
		const sameWorktree = `source=$(git -C "$1" rev-parse --absolute-git-dir) && target=$(git -C "$2" rev-parse --absolute-git-dir) && test "$source" = "$target"`
		if _, _, err := runAt(row.Host, "sh", "-c", sameWorktree, "sh", row.checkout(), target.Directory); err != nil {
			return reviewChanges{Unavailable: "The review link could not be matched to this session's Git worktree."}
		}
	}
	ref := "refs/worktree/sysinit/turn-reviews/" + target.Turn
	out, clipped, err := reviewGit(row.Host, target.Directory, "diff", "--no-ext-diff", "--no-textconv", "--no-color", ref+"/before", ref+"/after", "--")
	if err != nil {
		return reviewChanges{Unavailable: "Linked Git trees are unavailable."}
	}
	linked := reviewChanges{Source: "Linked Git snapshot " + target.Turn, Diff: reviewText(string(out)), Truncated: clipped}
	files, clipped, err := reviewGit(row.Host, target.Directory, "diff", "--name-status", ref+"/before", ref+"/after", "--")
	if err == nil && len(files) > 0 {
		linked.Files = strings.Split(strings.TrimSuffix(reviewText(string(files)), "\n"), "\n")
		linked.Truncated = linked.Truncated || clipped
	}
	return linked
}

type sessionReviewSection struct{ Title, Body string }

func (r sessionReview) sections() []sessionReviewSection {
	var sections []sessionReviewSection
	var b strings.Builder
	if r.Source != "" {
		fmt.Fprintln(&b, clean(r.Source))
	}
	if r.Environment != "" {
		fmt.Fprintln(&b, "Environment ·", r.Environment)
	}
	if r.ReceiptObservedAt != "" {
		fmt.Fprintln(&b, "Receipt recorded ·", r.ReceiptObservedAt)
	}
	if r.TurnStatus != "" {
		fmt.Fprintln(&b, "Recorded turn status ·", r.TurnStatus)
	}
	if r.MessagesTruncated {
		fmt.Fprintf(&b, "Showing the latest %d visible messages.\n", len(r.Messages))
	}
	if r.ConversationUnavailable != "" {
		fmt.Fprintln(&b, r.ConversationUnavailable)
	}
	for _, m := range r.Messages {
		fmt.Fprintf(&b, "\n%s\n%s\n", m.Role, m.Text)
	}
	sections = append(sections, sessionReviewSection{"Conversation", strings.TrimSpace(b.String())})
	b.Reset()
	if r.TurnID != "" {
		fmt.Fprintln(&b, "Native turn", clean(r.TurnID))
	}
	writeReviewChanges(&b, r.Turn)
	if r.LinkedTurn != nil {
		fmt.Fprintln(&b, "\nWorktree review link")
		writeReviewChanges(&b, *r.LinkedTurn)
	}
	sections = append(sections, sessionReviewSection{"Recorded turn", strings.TrimSpace(b.String())})
	b.Reset()
	writeReviewChanges(&b, r.WorkingTree)
	sections = append(sections, sessionReviewSection{"Checkout", strings.TrimSpace(b.String())})
	b.Reset()
	if r.TestsSource != "" {
		fmt.Fprintln(&b, strings.TrimSpace(r.TestsSource+" "+clean(r.TurnID)))
	}
	if r.TestsUnavailable != "" {
		fmt.Fprintln(&b, r.TestsUnavailable)
	}
	for _, test := range r.Tests {
		fmt.Fprintf(&b, "exit %d  %s\n", test.ExitCode, test.Command)
	}
	sections = append(sections, sessionReviewSection{"Tests", strings.TrimSpace(b.String())})
	return sections
}

func writeReviewChanges(b *strings.Builder, s reviewChanges) {
	if s.Source != "" {
		fmt.Fprintln(b, s.Source)
	}
	if s.Unavailable != "" {
		fmt.Fprintln(b, s.Unavailable)
	}
	for _, file := range s.Files {
		fmt.Fprintln(b, file)
	}
	if s.Diff != "" {
		fmt.Fprintln(b, strings.TrimRight(s.Diff, "\n"))
	}
	if s.Source != "" && len(s.Files) == 0 && s.Diff == "" && s.Unavailable == "" {
		fmt.Fprintln(b, "No changes.")
	}
	if s.Truncated {
		fmt.Fprintln(b, "Showing the beginning of the change record.")
	}
}

func (r sessionReview) String() string {
	var b strings.Builder
	fmt.Fprintf(&b, "%s\n%s · %s · %s\n", clean(r.Title), clean(r.Harness), clean(r.Host), clean(r.Status))
	if r.SessionID != "" {
		fmt.Fprintln(&b, clean(r.SessionID))
	}
	if r.Checkout != "" {
		fmt.Fprintln(&b, clean(r.Checkout), clean(r.Revision))
	}
	for _, section := range r.sections() {
		fmt.Fprintf(&b, "\n%s\n%s\n", section.Title, section.Body)
	}
	return strings.TrimSpace(b.String())
}
