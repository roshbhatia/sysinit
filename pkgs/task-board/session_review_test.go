package main

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/roshbhatia/go-utils/provider"
)

func TestReadOnlySessionReviewSeparatesTurnFromCheckout(t *testing.T) {
	root := t.TempDir()
	t.Setenv("CODEX_HOME", root)
	const id = "00000000-0000-4000-8000-000000000001"
	sessionDir := filepath.Join(root, "sessions", "2026", "12", "15")
	if err := os.MkdirAll(sessionDir, 0700); err != nil {
		t.Fatal(err)
	}
	transcript := `{"type":"event_msg","payload":{"type":"task_started","turn_id":"older"}}
{"type":"event_msg","payload":{"type":"item_completed","item":{"type":"CommandExecution","command":["go","test","./older"],"exit_code":0}}}
{"type":"event_msg","payload":{"type":"task_started","turn_id":"latest"}}
{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Review the patch"}]}}
{"type":"response_item","payload":{"type":"message","role":"assistant","channel":"analysis","content":[{"type":"output_text","text":"HIDDEN REASONING"}]}}
{"type":"response_item","payload":{"type":"message","role":"assistant","channel":"commentary","recipient":"functions.exec","content":[{"type":"output_text","text":"HIDDEN TOOL ARGUMENT"}]}}
{"type":"response_item","payload":{"type":"message","role":"assistant","channel":"final","content":[{"type":"output_text","text":"One test failed."}]}}
{"type":"response_item","payload":{"type":"function_call_output","output":"HIDDEN TOOL OUTPUT"}}
{"type":"event_msg","payload":{"type":"item_completed","turn_id":"older","item":{"type":"CommandExecution","command":["go","test","./other-turn"],"exit_code":0}}}
{"type":"event_msg","payload":{"type":"item_completed","turn_id":"latest","thread_id":"00000000-0000-4000-8000-000000000009","item":{"type":"CommandExecution","command":["go","test","./subagent"],"exit_code":0}}}
{"type":"event_msg","payload":{"type":"item_completed","item":{"type":"CommandExecution","command":["/bin/zsh","-lc","go test ./task-board"],"exit_code":1}}}
{"type":"event_msg","payload":{"type":"item_completed","item":{"type":"CommandExecution","command":["/bin/sh","-c","go test ./failed; true"],"exit_code":0}}}
{"type":"event_msg","payload":{"type":"item_completed","item":{"type":"FileChange","status":"completed","changes":{"turn.go":{"type":"update","unified_diff":"-old line\n+recorded line"}}}}}
{"type":"event_msg","payload":{"type":"task_complete"}}`
	if err := os.WriteFile(filepath.Join(sessionDir, "rollout-fixture-"+id+".jsonl"), []byte(transcript), 0600); err != nil {
		t.Fatal(err)
	}
	checkout := t.TempDir()
	for _, args := range [][]string{{"init", "-q"}, {"-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-qm", "initial"}} {
		if _, _, err := runCommand("git", append([]string{"-C", checkout}, args...)...); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.Join(checkout, "local.txt"), []byte("separate staged change"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, _, err := runCommand("git", "-C", checkout, "add", "local.txt"); err != nil {
		t.Fatal(err)
	}
	r, err := reviewSession(centerRow{Host: "local", Agent: "codex", SessionID: id, Repo: checkout, Status: "saved"})
	if err != nil {
		t.Fatal(err)
	}
	if r.Source != "Codex session file" || len(r.Messages) != 2 || r.Messages[1].Text != "One test failed." || r.TurnStatus != "done" || r.Status != "saved" {
		t.Fatal(r)
	}
	if len(r.Tests) != 1 || r.Tests[0].Command != "go test ./task-board" || r.Tests[0].ExitCode != 1 {
		t.Fatal(r.Tests)
	}
	if !slices.Equal(r.Turn.Files, []string{"update turn.go"}) || !strings.Contains(r.Turn.Diff, "recorded line") || strings.Contains(r.Turn.Diff, "local.txt") {
		t.Fatal(r.Turn)
	}
	if r.Revision == "" || !slices.Equal(r.WorkingTree.Files, []string{"A  local.txt"}) || !strings.Contains(r.WorkingTree.Diff, "separate staged change") {
		t.Fatal(r.WorkingTree)
	}
	if strings.Contains(r.String(), "HIDDEN") {
		t.Fatal("exposed private transcript events")
	}
}

func TestNativeReviewClaudeAndPiReadOnlyVisibleBranch(t *testing.T) {
	root := t.TempDir()
	t.Setenv("CLAUDE_CONFIG_DIR", root)
	const id = "00000000-0000-4000-8000-000000000002"
	dir := filepath.Join(root, "projects", "fixture")
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	content := `{"type":"user","message":{"role":"user","content":"Read this"}}
{"type":"assistant","isSidechain":true,"message":{"role":"assistant","content":"HIDDEN"}}
{"type":"user","isMeta":true,"message":{"role":"user","content":"HIDDEN"}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"thinking","text":"HIDDEN"},{"type":"text","text":"Here it is"}]}}`
	if err := os.WriteFile(filepath.Join(dir, id+".jsonl"), []byte(content), 0600); err != nil {
		t.Fatal(err)
	}
	r, err := reviewSession(centerRow{Host: "local", Agent: "claude", SessionID: id})
	if err != nil || r.Source != "Claude session file" || len(r.Messages) != 2 || strings.Contains(r.String(), "HIDDEN") {
		t.Fatal(r, err)
	}
	content = `{"type":"session","id":"pi-test"}
{"type":"message","id":"first","message":{"role":"user","content":"Read this"}}
{"type":"message","id":"abandoned","parentId":"first","message":{"role":"assistant","content":"HIDDEN"}}
{"type":"message","id":"final","parentId":"first","message":{"role":"assistant","content":[{"type":"thinking","text":"HIDDEN"},{"type":"text","text":"Here it is"}]}}`
	pi := filepath.Join(root, "pi.jsonl")
	if err := os.WriteFile(pi, []byte(content), 0600); err != nil {
		t.Fatal(err)
	}
	row := centerRow{Host: "local", Agent: "pi", SessionID: "pi-test", nativePath: pi}
	r, err = reviewSession(row)
	if err != nil || r.Source != "Pi session file" || len(r.Messages) != 2 || strings.Contains(r.String(), "HIDDEN") {
		t.Fatal(r, err)
	}
	row.SessionID = "different"
	if _, err = piConversation(row); err == nil {
		t.Fatal("read a Pi file for a different session")
	}
}

func TestOfflineReviewNeverCallsOwner(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
	r, err := reviewSession(centerRow{Host: "arrakis", Agent: "codex", SessionID: "fixture", Repo: "/proj", Status: "offline", remote: true})
	if err != nil || r.ConversationUnavailable != "session owner is offline" || r.WorkingTree.Unavailable == "" || r.TestsUnavailable == "" {
		t.Fatal(r, err)
	}
}

func TestSessionReviewLimitsLongVisibleMessages(t *testing.T) {
	root := t.TempDir()
	t.Setenv("CLAUDE_CONFIG_DIR", root)
	const id = "00000000-0000-4000-8000-000000000004"
	dir := filepath.Join(root, "projects", "fixture")
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	var transcript strings.Builder
	for i := 0; i < 30; i++ {
		transcript.WriteString(`{"type":"user","message":{"role":"user","content":"` + strings.Repeat("界", 3000) + `"}}` + "\n")
	}
	transcript.WriteString(`{"type":"assistant","message":{"role":"assistant","content":"Newest message"}}`)
	if err := os.WriteFile(filepath.Join(dir, id+".jsonl"), []byte(transcript.String()), 0600); err != nil {
		t.Fatal(err)
	}
	r, err := reviewSession(centerRow{Host: "local", Agent: "claude", SessionID: id})
	if err != nil || !r.MessagesTruncated || len(r.Messages) > 24 || r.Messages[len(r.Messages)-1].Text != "Newest message" {
		t.Fatal("latest message missing or no truncation notice", err)
	}
	var total int
	for _, m := range r.Messages {
		total += len(m.Text)
	}
	if total > reviewMessageLimit {
		t.Fatalf("returned %d bytes", total)
	}
}

func TestSessionReviewUnbornGitBranch(t *testing.T) {
	dir := t.TempDir()
	if _, _, err := runCommand("git", "-C", dir, "init", "-q"); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "first.txt"), []byte("initial content"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, _, err := runCommand("git", "-C", dir, "add", "first.txt"); err != nil {
		t.Fatal(err)
	}
	r := sessionReview{Checkout: dir}
	r.readCheckout(centerRow{Host: "local"})
	if r.Revision != "" || !strings.Contains(r.WorkingTree.Diff, "+initial content") || !slices.Equal(r.WorkingTree.Files, []string{"A  first.txt"}) {
		t.Fatal(r.WorkingTree)
	}
}

func TestReviewHostedReceiptReadsOnlySubmittedEvidence(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("PATH", t.TempDir())
	receipt := cloudReceipt{Harness: "codex", SessionID: "task_e1234567890123456789012345678901", Environment: "test-environment", Repository: "/source/at-submission", Revision: strings.Repeat("a", 40), Observed: time.Date(2026, 12, 15, 12, 0, 0, 0, time.UTC)}
	if err := saveCloudReceipt(receipt); err != nil {
		t.Fatal(err)
	}
	row := centerRow{Host: "cloud", Agent: receipt.Harness, SessionID: receipt.SessionID, Repo: "/another/local/checkout", source: &provider.Manifest{Name: "hosted"}}
	r, err := reviewSession(row)
	if err != nil || r.Status != "unknown" || r.Checkout != receipt.Repository || r.Revision != receipt.Revision || r.Environment != receipt.Environment || r.ReceiptObservedAt != "2026-12-15T12:00:00Z" {
		t.Fatal(r, err)
	}
	if r.ConversationUnavailable == "" || r.WorkingTree.Unavailable == "" || r.TestsUnavailable == "" || len(r.Messages) > 0 || len(r.Tests) > 0 {
		t.Fatal("receipt claimed live evidence")
	}
}

func TestReviewKeepsNativeTurnEvidenceWhenReadingCaptureAndLinkedTrees(t *testing.T) {
	root := t.TempDir()
	t.Setenv("HOME", root)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(root, "config"))
	t.Setenv("GIT_CONFIG_NOSYSTEM", "1")
	t.Setenv("CODEX_HOME", root)
	t.Setenv("PATH", root+string(os.PathListSeparator)+os.Getenv("PATH"))
	const id = "00000000-0000-4000-8000-000000000003"
	const snapshot = "0123456789abcdef"
	transcript := `{"type":"event_msg","payload":{"type":"task_started","turn_id":"native-latest"}}
{"type":"response_item","payload":{"type":"function_call","name":"toolfn"}}
{"type":"event_msg","payload":{"type":"turn_diff","unified_diff":"diff --git a/new file.txt b/new file.txt\n--- a/new file.txt\n+++ b/new file.txt\n@@ -1 +1 @@\n-old\n+new native patch\n"}}
{"type":"event_msg","payload":{"type":"item_completed","item":{"type":"CommandExecution","command":["go","test","./latest"],"exit_code":1}}}
{"type":"event_msg","payload":{"type":"task_complete","turn_id":"native-latest"}}`
	handoffFixtureFile(t, filepath.Join(root, "sessions", "2026", "12", "15", "rollout-fixture-"+id+".jsonl"), transcript)
	atuin := filepath.Join(root, "atuin")
	handoffFixtureFile(t, atuin, "#!/bin/sh\nprintf '%s\\n' '{\"session\":{\"session_id\":\""+id+"\",\"harness\":\"codex\",\"atuin_id\":\"own\"},\"messages\":[{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"Captured request\"}]}]}'\n")
	if err := os.Chmod(atuin, 0700); err != nil {
		t.Fatal(err)
	}
	repo := t.TempDir()
	git := func(args ...string) string {
		t.Helper()
		out, _, err := runCommand("git", append([]string{"-C", repo}, args...)...)
		if err != nil {
			t.Fatal(err)
		}
		return strings.TrimSpace(string(out))
	}
	git("init", "-q")
	before := git("write-tree")
	handoffFixtureFile(t, filepath.Join(repo, "earlier.txt"), "linked change\n")
	git("add", "earlier.txt")
	after := git("write-tree")
	git("update-ref", "refs/worktree/sysinit/turn-reviews/"+snapshot+"/before", before)
	git("update-ref", "refs/worktree/sysinit/turn-reviews/"+snapshot+"/after", after)
	resolver := filepath.Join(root, "agent-review-link")
	handoffFixtureFile(t, resolver, "#!/bin/sh\nprintf '{\"directory\":\"%s\",\"turn\":\""+snapshot+"\"}\\n' \"$RESOLVED_DIR\"\n")
	if err := os.Chmod(resolver, 0700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("RESOLVED_DIR", repo)
	row := centerRow{Host: "local", Agent: "codex", SessionID: id, capture: "own", Status: "saved", Repo: repo, Review: "review://worktree/" + snapshot + "?turn=" + snapshot}
	r, err := reviewSession(row)
	if err != nil || len(r.Messages) != 1 || r.Messages[0].Text != "Captured request" || r.Source != "Atuin capture" {
		t.Fatal("missing visible capture", r.Source, r.Messages, err)
	}
	if !strings.Contains(r.Turn.Diff, "+new native patch") || !slices.Equal(r.Turn.Files, []string{"new file.txt"}) || r.TurnID != "native-latest" || r.TestsSource != "Codex session file" || len(r.Tests) != 1 || r.Tests[0].ExitCode != 1 {
		t.Fatal("native evidence changed", r.Turn, r.Tests, r.TurnID)
	}
	if r.LinkedTurn == nil || !strings.Contains(r.LinkedTurn.Diff, "linked change") || !strings.Contains(r.String(), "Worktree review link") {
		t.Fatal("missing separately labelled linked trees", r.LinkedTurn)
	}
	// The other worktree shares objects and a repository with the source, but
	// owns different worktree-local refs.
	git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.org", "-c", "commit.gpgsign=false", "commit", "-qm", "fixture")
	other := filepath.Join(root, "other-worktree")
	git("worktree", "add", "-q", "--detach", other)
	t.Setenv("RESOLVED_DIR", other)
	got := readLinkedTurn(row)
	if got.Diff != "" || !strings.Contains(got.Unavailable, "matched to this session") {
		t.Fatalf("accepted review link in another worktree: %+v", got)
	}
}

func TestCodexAggregateDiffKeepsFileChangeMetadata(t *testing.T) {
	const edit = `{"type":"event_msg","payload":{"type":"item_completed","item":{"type":"FileChange","status":"completed","changes":{"source.go":{"type":"update","move_path":"renamed.go","unified_diff":"old partial patch"}}}}}`
	const aggregate = `{"type":"event_msg","payload":{"type":"turn_diff","unified_diff":"complete patch"}}`
	for _, records := range [][]string{{edit, aggregate}, {aggregate, edit}, {edit, aggregate, edit}} {
		var c conversation
		c.readCodex([]byte(strings.Join(records, "\n")))
		if c.turn.Diff != "complete patch" || !slices.Equal(c.turn.Files, []string{"update source.go → renamed.go"}) {
			t.Fatalf("aggregate diff or file metadata lost: %+v", c.turn)
		}
	}
}
