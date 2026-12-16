package main

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/roshbhatia/go-utils/cell"
	"github.com/roshbhatia/go-utils/provider"
)

func TestCenterDetailsAndBack(t *testing.T) {
	m := newCenter("", "", false)
	m.data.rows = []centerRow{{
		ID: "one", Agent: "codex", Title: "Navigation", Request: "Make pane navigation visible",
		Reason: "go test ./task-board", Status: "working", Host: "local", Workspace: "sysinit",
		Address: "pane:" + strings.Repeat("a", 64) + ":1",
	}}
	next, _ := m.Update(tea.WindowSizeMsg{Width: 80, Height: 24})
	m = next.(center)
	for _, want := range []string{"Make pane navigation visible", "Enter Review", "a Attach"} {
		if !strings.Contains(m.View(), want) {
			t.Fatalf("overview is missing %q", want)
		}
	}
	review, _ := m.update(tea.KeyMsg{Type: tea.KeyEnter})
	if got := review.(center).screen; got.operation != "review" || got.row.ID != "one" {
		t.Fatalf("Enter opened %+v", got)
	}
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'d'}})
	m = next.(center)
	for _, want := range []string{"Latest captured request", "go test ./task-board", "Esc back", "Enter Review"} {
		if !strings.Contains(m.View(), want) {
			t.Fatalf("details are missing %q", want)
		}
	}
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyEsc})
	if back := next.(center); back.detail || back.selected().ID != "one" {
		t.Fatal("Esc should restore the overview selection")
	}
	next, _ = next.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{']'}})
	if next.(center).view != 1 {
		t.Fatal("] should go to the next view")
	}
}

func TestCenterUsesExactCapturedThread(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	at := filepath.Join(dir, "atuin")
	probe := `#!/bin/sh
printf '%s\n' '{"session":{"harness":"codex","session_id":"thread"},"messages":[{"role":"user","content":[{"type":"text","text":"Old request"}]},{"role":"user","content":[{"type":"text","text":"Latest request"}]},{"role":"user","content":[{"type":"text","text":"<environment_context>"}]},{"role":"assistant","content":[]}]}'`
	if err := os.WriteFile(at, []byte(probe), 0700); err != nil {
		t.Fatal(err)
	}
	rows := []centerRow{
		{Host: "local", Agent: "codex", SessionID: "thread", Status: "working"},
		{Host: "arrakis", Agent: "codex", SessionID: "thread", Status: "working"},
		{Host: "local", Agent: "opencode", SessionID: "thread", Status: "working"},
	}
	rows = addCapturedThreads(rows, []capturedThread{{Harness: "codex", ID: "thread", Host: "here", Capture: "capture-1", Preview: "Project title"}, {Harness: "codex", ID: "unrelated", Host: "elsewhere", Capture: "capture-2"}}, "here", "/home/test", "local")
	if len(rows) != 3 || rows[0].Title != "Project title" || rows[0].capture != "capture-1" || rows[1].capture != "" || rows[2].capture != "" {
		t.Fatal(rows)
	}
	c, err := capturedConversation(rows[0])
	if err != nil || len(c.events) != 2 || c.events[1].text != "Latest request" {
		t.Fatal(c, err)
	}
	if _, err = capturedConversation(centerRow{Host: "local", Agent: "codex", SessionID: "other"}); err == nil {
		t.Fatal("accepted another session")
	}
}

func TestCenterPreviewFitsPane(t *testing.T) {
	m := newCenter("", "", false)
	m.data.rows = []centerRow{{ID: "one", Status: "waiting", Area: "personal",
		Title:  "Confirm the rollout gate",
		Reason: strings.Repeat("The verification log needs a closer look. ", 20),
		Host:   "local", Workspace: "fixture", Agent: "OpenCode"}}
	for _, size := range []tea.WindowSizeMsg{
		{Width: 170, Height: 32}, {Width: 100, Height: 20}, {Width: 80, Height: 25},
		{Width: 45, Height: 13}, {Width: 25, Height: 8},
	} {
		next, _ := m.Update(size)
		m = next.(center)
		lines := strings.Split(m.View(), "\n")
		if len(lines) > size.Height {
			t.Fatalf("%dx%d: drew %d rows", size.Width, size.Height, len(lines))
		}
		for _, line := range lines {
			if cell.Width(line) > size.Width {
				t.Fatalf("%dx%d: overflowing line %q", size.Width, size.Height, line)
			}
		}
		if size.Width >= 100 && !strings.Contains(m.View(), "Confirm the rollout gate") {
			t.Fatalf("missing selected preview at %dx%d", size.Width, size.Height)
		}
	}
}

func TestCenterDragsOnlyThePreviewDivider(t *testing.T) {
	for _, size := range []tea.WindowSizeMsg{{Width: 132, Height: 30}, {Width: 80, Height: 24}} {
		m := newCenter("", "", false)
		update := func(msg tea.Msg) {
			next, _ := m.Update(msg)
			m = next.(center)
		}
		update(size)
		vertical := size.Width >= 100
		position := func() int {
			width, height, _, _ := m.boxSizes()
			if vertical {
				return width + 1
			}
			return 3 + height
		}
		mouse := func(action tea.MouseAction, at int) {
			x, y := 8, at
			if vertical {
				x, y = at, 6
			}
			update(tea.MouseMsg{Action: action, Button: tea.MouseButtonLeft, X: x, Y: y})
		}
		initial := position()
		mouse(tea.MouseActionPress, initial-3)
		mouse(tea.MouseActionMotion, initial+3)
		mouse(tea.MouseActionRelease, initial+3)
		if position() != initial {
			t.Fatal("drag outside divider moved it", size)
		}
		mouse(tea.MouseActionPress, initial)
		mouse(tea.MouseActionMotion, initial+3)
		mouse(tea.MouseActionRelease, initial+3)
		mouse(tea.MouseActionMotion, initial-2)
		if position() != initial+3 {
			t.Fatalf("%v: divider at %d, want %d after release", size, position(), initial+3)
		}
	}
}

func TestCenterSessionUsesExactLinksAndSeparatesScopes(t *testing.T) {
	m := newCenter("", "", false)
	m.view = 1
	m.data.origin.Address = "pane"
	m.data.origin.Pane.Workspace = "origin"
	m.data.origin.Pane.Cwd = "file:///checkout/subdir"
	m.data.rows = []centerRow{
		{ID: "live", Host: "local", Workspace: "reported session", MuxWorkspace: "origin", Area: "personal", TaskID: "linked"},
		{ID: "other-host", Host: "arrakis", Workspace: "origin", Area: "personal"},
		{ID: "linked-host", Host: "arrakis", Workspace: "different", Area: "personal", TaskID: "linked"},
		{ID: "saved", Repo: "/checkout", Area: "work", Status: "saved"},
		{ID: "prefix", Repo: "/checkout-other", Area: "personal"},
	}
	m.scope = 2
	rows := m.rows()
	if len(rows) != 2 || rows[0].ID != "live" || rows[1].ID != "linked-host" {
		t.Fatalf("unexpected session rows for Personal: %+v", rows)
	}
	m.scope = 1
	rows = m.rows()
	if len(rows) != 1 || rows[0].ID != "saved" {
		t.Fatalf("unexpected session rows for Work: %+v", rows)
	}
}

func TestCenterHandoffRequiresExactTurn(t *testing.T) {
	c := &card{}
	for _, note := range []string{"An old review://worktree/abcd", "Review: review://worktree/abcd?turn=efgh\nPlan: `/tmp/My plan.md`"} {
		c.Task.Annotations = append(c.Task.Annotations, struct {
			Entry       string `json:"entry"`
			Description string `json:"description"`
		}{Description: note})
	}
	review, plan := centerLinks(centerRow{}, c)
	if review != "review://worktree/abcd?turn=efgh" || plan != "/tmp/My plan.md" {
		t.Fatalf("got review %q and plan %q", review, plan)
	}
}

func TestCenterHonorsProviderTimeout(t *testing.T) {
	manifest := provider.Manifest{
		Version: provider.Version, Name: "slow", Description: "Delayed discovery",
		Command: []string{"/bin/sh", "-c", `read -r request
			sleep 0.2
			printf '%s\n' '{"version":"provider/v1","kind":"result","requestId":"agent-center","status":"ok","output":[]}'`},
		Defaults: provider.Defaults{Timeout: provider.Duration(20 * time.Millisecond)},
		Actions:  map[string]provider.Action{"agent-center.discover": {Description: "List sessions"}},
	}
	if _, err := invokeCenterProvider(manifest, "discover", nil); err == nil {
		t.Fatal("slow provider completed after its discovery deadline")
	}
	manifest.Defaults.Timeout = provider.Duration(5 * time.Second)
	if _, err := invokeCenterProvider(manifest, "discover", nil); err != nil {
		t.Fatalf("same provider failed with enough time to finish: %v", err)
	}
}

func TestProviderTerminalSelection(t *testing.T) {
	manifest := provider.Manifest{
		Version: provider.Version, Name: "test", Description: "Terminal test",
		Command: []string{"/bin/sh", "-c", `
			IFS= read -r request
			case "$request" in *'"id":"box-one/attach"'*) ;; *) exit 7 ;; esac
			printf '%s\n' '{"version":"provider/v1","kind":"result","requestId":"agent-center","status":"ok","output":["/bin/echo","two words"]}'
		`},
		Actions: map[string]provider.Action{"agent-center.terminal": {Description: "Open terminal"}},
	}
	row := centerRow{ID: "one", Status: "available", Host: "demo", source: &manifest}
	row.Terminal.Browse = "box-one/attach"
	m := newCenter("", "", false)
	m.data.rows = []centerRow{row}
	next, cmd := m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	if cmd != nil || !next.(center).detail {
		t.Fatal("Enter on a runtime should open details without calling its terminal provider")
	}
	_, cmd = m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("B")})
	if cmd == nil {
		t.Fatal("B did not resolve the selected provider target")
	}
	if args, ok := cmd().(centerTerminal); !ok || !slices.Equal(args, []string{"/bin/echo", "two words"}) {
		t.Fatalf("unexpected provider terminal argv: %v", args)
	}
}

func TestCenterProviderActionsIdentifyHostAndHarness(t *testing.T) {
	log := filepath.Join(t.TempDir(), "requests")
	t.Setenv("PROVIDER_REQUESTS", log)
	manifest := provider.Manifest{
		Version: provider.Version, Name: "fixture", Description: "Fixture session provider",
		Command: []string{"/bin/sh", "-c", `
			IFS= read -r request
			printf '%s\n' "$request" >> "$PROVIDER_REQUESTS"
			printf '%s\n' '{"version":"provider/v1","kind":"result","requestId":"agent-center","status":"ok","output":"readable transcript"}'
		`},
		Actions: map[string]provider.Action{
			"agent-center.transcript": {Description: "Read transcript"},
			"agent-center.resume":     {Description: "Resume session"},
			"agent-center.send":       {Description: "Send message"},
		},
	}
	for _, host := range []string{"box-a", "box-b"} {
		row := centerRow{Host: host, Agent: "fixture-agent", SessionID: "same-id", Status: "saved", source: &manifest}
		c, err := readConversation(row, conversation{})
		if err != nil || len(c.events) != 1 || c.events[0].text != "readable transcript" {
			t.Fatal("transcript", c.events, err)
		}
		if result := sendReply(row, "hello")().(replyResult); result.err != nil {
			t.Fatal("send", result.err)
		}
		if cmd, err := attachSessionCommand(row, true); err != nil || cmd != nil {
			t.Fatal("resume", cmd, err)
		}
	}
	raw, err := os.ReadFile(log)
	if err != nil {
		t.Fatal(err)
	}
	lines := strings.Split(strings.TrimSpace(string(raw)), "\n")
	if len(lines) != 6 {
		t.Fatalf("unexpected request count %d", len(lines))
	}
	for i, line := range lines {
		var req struct {
			Operation string
			Input     map[string]string
		}
		if err := json.Unmarshal([]byte(line), &req); err != nil {
			t.Fatal(err)
		}
		host := []string{"box-a", "box-b"}[i/3]
		op := []string{"transcript", "send", "resume"}[i%3]
		if req.Operation != op || req.Input["session_id"] != "same-id" || req.Input["host"] != host || req.Input["harness"] != "fixture-agent" || (op == "send" && req.Input["text"] != "hello") {
			t.Fatalf("incorrect %s target on %s: %#v", op, host, req)
		}
	}
}

func TestCenterFollowsSelectedFileAndKeepsDraftOnFailure(t *testing.T) {
	root := t.TempDir()
	t.Setenv("CODEX_HOME", root)
	dir := filepath.Join(root, "sessions", "2026", "12", "01")
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	const id = "0199ab00-0000-7000-9000-000000000001"
	file := filepath.Join(dir, "rollout-test-"+id+".jsonl")
	records := `{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Which build is running?"}]}}
{"type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{\"cmd\":\"nix build\"}"}}
{"type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"The Darwin build."}]}}
{"type":"response_item","payload":{"type":"reasoning","summary":"private"}}
{"partial":`
	if err := os.WriteFile(file, []byte(records), 0600); err != nil {
		t.Fatal(err)
	}
	row := centerRow{ID: "one", Agent: "codex", Host: "local", Status: "done", SessionID: id}
	m := newCenter("", "", false)
	m.data.rows = []centerRow{row, {ID: "remote", Host: "arrakis", Agent: "codex", SessionID: id, Status: "done"}}
	_, poll := m.Update(conversationPoll(m.generation))
	next, _ := m.Update(poll())
	m = next.(center)
	for _, want := range []string{"Which build is running?", "nix build", "The Darwin build.", "m Reply"} {
		if !strings.Contains(m.View(), want) {
			t.Fatalf("missing %q", want)
		}
	}
	key := func(k string) tea.KeyMsg { return tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune(k)} }
	next, _ = m.Update(key("m"))
	next, _ = next.Update(key("please retry"))
	next, send := next.Update(tea.KeyMsg{Type: tea.KeyEnter})
	if send == nil || !next.(center).sending {
		t.Fatal("missing send command")
	}
	next, duplicate := next.Update(tea.KeyMsg{Type: tea.KeyEnter})
	if duplicate != nil {
		t.Fatal("double submit")
	}
	next, _ = next.Update(replyResult{err: os.ErrPermission})
	if next.(center).draft.Value() != "please retry" || next.(center).recipient.SessionID != id {
		t.Fatal("lost failed draft")
	}
	next, _ = next.Update(tea.KeyMsg{Type: tea.KeyEsc})
	next, _ = next.Update(key("j"))
	next, _ = next.Update(conversationLoaded{generation: m.generation, data: m.conversation})
	if strings.Contains(next.View(), "The Darwin build.") || strings.Contains(next.View(), "m Reply") {
		t.Fatal("old transcript or local send leaked into remote selection")
	}
}

func TestOpenCodeMessagesAndReply(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	script := `#!/bin/sh
[ "$1" = api ] && [ "$3" = --param ] && [ "$4" = sessionID=ses_fixture ] || exit 2
case "$2" in
session.message.list) printf '%s' '{"data":[{"type":"assistant","content":[{"type":"tool","name":"git"},{"type":"text","text":"Branch is clean."}]},{"type":"user","text":"Check my branch"}]}' ;;
session.prompt) [ "$5" = --data ] && [ "$6" = '{"delivery":"queue","text":"Show the diff"}' ] || exit 3
printf '%s' '{"data":{"sessionID":"ses_fixture"}}' ;;
*) exit 4 ;;
esac`
	if err := os.WriteFile(filepath.Join(dir, "opencode"), []byte(script), 0700); err != nil {
		t.Fatal(err)
	}
	row := centerRow{Agent: "opencode", Host: "local", SessionID: "ses_fixture"}
	c, err := readConversation(row, conversation{})
	if err != nil || len(c.events) != 3 || c.events[0].role != "You" || c.events[1].text != "git" || c.events[2].text != "Branch is clean." {
		t.Fatal(c, err)
	}
	if result := sendReply(row, "Show the diff")().(replyResult); result.err != nil {
		t.Fatal(result.err)
	}
	row.Host = "arrakis"
	if sendReply(row, "Show the diff")().(replyResult).err == nil {
		t.Fatal("local transport accepted remote target")
	}
}

func TestCenterPreviewUsesOnlyCurrentTurn(t *testing.T) {
	m := newCenter("", "", false)
	m.data.rows = []centerRow{{ID: "test", Title: "Deploy the build", Status: "waiting", Host: "local", SessionID: "test", Agent: "codex", lastReply: "Obsolete cached answer"}}
	m.conversation.events = []exchange{{"You", "Make the first build"}, {"Agent", "First build passed"}, {"Tool", "obsolete command"}, {"You", "Compare the revisions"}}
	m.updateInspector()
	body := m.inspector.View()
	for _, stale := range []string{"First build passed", "obsolete command", "Obsolete cached answer"} {
		if strings.Contains(body, stale) {
			t.Fatalf("new turn shows %q", stale)
		}
	}
	m.conversation.events = append(m.conversation.events, exchange{"Agent", "Which base revision?"})
	m.updateInspector()
	body = m.inspector.View()
	if !strings.Contains(body, "Compare the revisions") || !strings.Contains(body, "Which base revision?") || strings.Index(body, "Which base revision?") > strings.Index(body, "Compare the revisions") {
		t.Fatal(body)
	}
}

func TestCenterHistoryAndSelectionDuringDiscovery(t *testing.T) {
	m := newCenter("", "", false)
	for i := range recentSessions + 3 {
		m.data.rows = append(m.data.rows, centerRow{ID: fmt.Sprint(i), Title: fmt.Sprintf("archive %d", i), Status: "saved", Since: int64(i)})
	}
	if len(m.rows()) != recentSessions {
		t.Fatal("overview did not bound history")
	}
	next, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("z")})
	if len(next.(center).rows()) != recentSessions+3 {
		t.Fatal("missing expanded history")
	}
	m.search.SetValue("archive 0")
	if len(m.rows()) != 1 || m.selected().ID != "0" {
		t.Fatal("search omitted an older session")
	}
	m.search.Reset()
	data := m.data
	data.rows = append(slices.Clone(data.rows), centerRow{ID: "urgent", Title: "Approve the change", Status: "waiting"})
	next, _ = m.Update(sessionSourceLoaded{source: "local/activity", rows: data.rows})
	if next.(center).selected().ID != "urgent" {
		t.Fatal("initial discovery did not prioritize waiting session")
	}
	m.selectionTouched = true
	next, _ = m.Update(sessionSourceLoaded{source: "local/activity", rows: data.rows})
	if next.(center).selected().ID != m.selected().ID {
		t.Fatal("refresh moved a deliberate selection")
	}
}

func TestRemoteCaptureKeepsItsOwner(t *testing.T) {
	t.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "local arrakis arrakis.local")
	m := newCenter("", "", false)
	const capture = "11111111111111111111111111111111"
	for _, machine := range []string{"local", "arrakis"} {
		rows := addCapturedThreads(nil, []capturedThread{{Host: "host-id", Harness: "opencode", ID: "ses_exact", Capture: capture, Preview: machine + " session"}}, "host-id", t.TempDir(), machine)
		next, _ := m.Update(sessionSourceLoaded{source: machine + "/activity", rows: rows})
		m = next.(center)
	}
	if len(m.rows()) != 2 || m.rows()[0].ID == m.rows()[1].ID {
		t.Fatal("aliased captures from different machines")
	}
	m.machine = "arrakis"
	row := m.selected()
	if row == nil || row.Host != "arrakis" || !row.remote || !row.canReply() {
		t.Fatalf("wrong target: %+v", row)
	}
	cmd, err := threadsPicker(row.Host, row.capture)
	if err != nil || cmd.Args[len(cmd.Args)-2] != "arrakis" || !strings.HasSuffix(cmd.Args[len(cmd.Args)-1], capture) {
		t.Fatal(cmd, err)
	}
}

func TestSSHReplyPreservesText(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("REPLY_BODY", filepath.Join(dir, "reply"))
	for name, script := range map[string]string{
		"ssh": `[ "$6" = arrakis ] && [ "$7" = 'sh -s' ] || exit 7
export PROBE_MACHINE="$6"
exec sh -s`,
		"codex": `[ "$PROBE_MACHINE" = arrakis ] && [ "$1" = queue ] && [ "$2" = --thread ] && [ "$3" = 0199ab00-0000-7000-9000-000000000001 ] || exit 8
printf '%s' "${4#--message=}" > "$REPLY_BODY"`,
	} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("#!/bin/sh\n"+script), 0700); err != nil {
			t.Fatal(err)
		}
	}
	row := centerRow{Host: "arrakis", remote: true, Agent: "codex", SessionID: "0199ab00-0000-7000-9000-000000000001"}
	message := "What's the difference between \"$HOME\" and\nits expanded value?"
	if result := sendReply(row, message)().(replyResult); result.err != nil {
		t.Fatal(result.err)
	}
	got, err := os.ReadFile(os.Getenv("REPLY_BODY"))
	if err != nil || string(got) != message {
		t.Fatal(string(got), err)
	}
}

func TestCenterTracksAcknowledgedReplyOnItsOwnHost(t *testing.T) {
	m := newCenter("", "", false)
	row := centerRow{ID: "remote", Agent: "opencode", SessionID: "ses_same", Host: "arrakis", remote: true, Status: "working", Title: "Fix router retries"}
	other := row
	other.ID, other.Host, other.remote = "local", "local", false
	m.data.rows = []centerRow{row, other}
	m.recipient = &row
	m.draft.SetValue("Run the tests")
	next, _ := m.Update(replyResult{messageID: "msg_reply"})
	m = next.(center)
	if m.selected().Status != "queued" || m.rows()[1].Status != "working" {
		t.Fatal(m.rows())
	}
	poll := func(c conversation) {
		next, _ := m.Update(conversationLoaded{generation: m.generation, data: c})
		m = next.(center)
	}
	poll(conversation{status: "done", messages: []observedMessage{{id: "msg_older", text: "Run the tests"}}})
	if m.selected().Status != "queued" {
		t.Fatal("an older turn consumed the queued receipt")
	}
	poll(conversation{status: "waiting", reason: "Allow nix build?", messages: []observedMessage{{id: "msg_older"}}})
	if !strings.Contains(m.View(), "Allow nix build?") || len(m.pending[row.sessionKey()]) != 1 {
		t.Fatal(m.View())
	}
	poll(conversation{status: "working", messages: []observedMessage{{id: "msg_reply"}}})
	if m.selected().Status != "working" || len(m.pending[row.sessionKey()]) != 0 {
		t.Fatal(m.View())
	}
	poll(conversation{status: "done"})
	if m.selected().Status != "done" || m.selected().ID != "remote" {
		t.Fatal(m.rows())
	}
}

func TestCodexTurnEvidence(t *testing.T) {
	var c conversation
	c.readCodex([]byte(`{"type":"event_msg","payload":{"type":"task_started","turn_id":"t"}}
{"timestamp":"2026-12-02T10:00:00Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Build it"}]}}
{"type":"response_item","payload":{"type":"function_call","name":"functions.request_user_input","call_id":"q","arguments":"{\"questions\":[{\"question\":\"Which host?\"}]}"}}
{"type":"event_msg","payload":{"type":"token_count"}}
{"type":"response_item","payload":{"type":"function_call_output","call_id":"other"}}`))
	if c.status != "waiting" || c.reason != "Which host?" || len(c.messages) != 1 || c.messages[0].at.IsZero() {
		t.Fatal(c)
	}
	var completed conversation
	completed.readCodex([]byte(`{"type":"event_msg","payload":{"type":"task_complete","turn_id":"t"}}`))
	if completed.status != "done" {
		t.Fatal(completed)
	}
}

func TestOpenCodePendingPermission(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	script := `#!/bin/sh
case "$2" in
session.message.list) echo '{"data":[{"id":"old","type":"idle","outcome":"succeeded"}]}' ;;
session.active) echo '{"data":{"ses_child":{"type":"running"}}}' ;;
session.form.list) echo '{"data":[{"id":"form_child","sessionID":"ses_child","title":"Other question"}]}' ;;
session.permission.list) echo '{"data":[{"id":"perm_root","sessionID":"ses_root","message":"Allow build?"}]}' ;;
session.permission.reply) [ "$4" = "sessionID=ses_root" ] && [ "$6" = "requestID=perm_root" ] && [ "$8" = '{"decision":"reject"}' ] ;;
*) exit 2 ;;
esac`
	if err := os.WriteFile(filepath.Join(dir, "opencode"), []byte(script), 0700); err != nil {
		t.Fatal(err)
	}
	row := centerRow{Host: "local", Agent: "opencode", SessionID: "ses_root"}
	c, err := readConversation(row, conversation{})
	if err != nil || c.status != "waiting" || c.reason != "Allow build?" {
		t.Fatal(c, err)
	}
	if result := c.input.send(row, "run the build")().(replyResult); result.err == nil {
		t.Fatal("ordinary text made a permission decision")
	}
	if result := c.input.send(row, "reject")().(replyResult); result.err != nil {
		t.Fatal(result.err)
	}
}

// Exercise refresh, key order, and window sizes against the actual UI model.
// Never execute a returned command; it would operate on a real agent session.
func FuzzSavedSessionNavigation(f *testing.F) {
	f.Add([]byte{0, 4, 0, 2, 0}, uint8(80), uint8(24))
	f.Add([]byte{3, 1, 0, 4}, uint8(1), uint8(1))
	f.Fuzz(func(t *testing.T, events []byte, width, height uint8) {
		m := newCenter("", "", false)
		m.data.rows = []centerRow{{ID: "saved", saved: "thread", Agent: "claude", SessionID: "thread", Host: "local", Status: "saved", Address: "pane:" + strings.Repeat("a", 64) + ":1"}}
		if len(events) > 80 {
			events = events[:80]
		}
		for _, event := range events {
			var msg tea.Msg
			switch event % 6 {
			case 0:
				msg = tea.KeyMsg{Type: tea.KeyEnter}
			case 1:
				msg = tea.KeyMsg{Type: tea.KeyEsc}
			case 2:
				msg = tea.KeyMsg{Type: tea.KeyDown}
			case 3:
				msg = tea.KeyMsg{Type: tea.KeyUp}
			case 4:
				msg = tea.WindowSizeMsg{Width: int(width) + 1, Height: int(height) + 1}
			case 5:
				msg = tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune{'d'}}
			}
			next, _ := m.Update(msg)
			m = next.(center)
			if event%6 == 0 && m.screen.operation != "review" {
				t.Fatal("Enter on a saved session left its read-only review")
			}
			_ = m.View()
		}
	})
}

func TestSessionScreenKeepsItsSourceDuringDiscovery(t *testing.T) {
	m := newCenter("", "", false)
	row := centerRow{ID: "native:old", SessionID: "exact", Host: "local", Agent: "claude", Status: "saved", Title: "Prepare release"}
	m.data.rows = []centerRow{row}
	next, _ := m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	m = next.(center)
	opened := m.screenID
	incoming := []centerRow{{ID: "remote:other", SessionID: "exact", Host: "arrakis", Agent: "codex", Status: "waiting"}}
	m.machines = []string{"arrakis"}
	next, _ = m.Update(sessionSourceLoaded{source: "arrakis/activity", rows: incoming})
	m = next.(center)
	if m.screen.row != row {
		t.Fatal("remote discovery changed the open review")
	}
	next, _ = m.Update(centerScreenLoaded{id: opened, body: "Exact transcript\nCurrent checkout\nUnverified tests"})
	m = next.(center)
	if !strings.Contains(m.View(), "Exact transcript") {
		t.Fatal("the selected review was not rendered")
	}
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyEsc})
	next, _ = next.Update(tea.KeyMsg{Type: tea.KeyEnter})
	next, _ = next.Update(centerScreenLoaded{id: opened, body: "Obsolete response"})
	if strings.Contains(next.View(), "Obsolete response") {
		t.Fatal("a late result from the closed review replaced a newer one")
	}
}

func TestCenterHandoffRequiresExplicitApply(t *testing.T) {
	m := newCenter("", "", false)
	m.machines = []string{"arrakis"}
	m.data.rows = []centerRow{{ID: "one", SessionID: "exact", Host: "local", Agent: "claude", Status: "saved"}}
	key := func(k string) {
		next, _ := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune(k)})
		m = next.(center)
	}
	enter := func() tea.Cmd { next, cmd := m.Update(tea.KeyMsg{Type: tea.KeyEnter}); m = next.(center); return cmd }
	key("H")
	key("j")
	if enter() == nil || m.screen.host != "arrakis" {
		t.Fatal("host selection didn't read the chosen host")
	}
	next, _ := m.Update(centerScreenLoaded{id: m.screenID, options: []string{"goose", "claude"}})
	m = next.(center)
	if enter() == nil || m.screen.harness != "goose" || m.screen.step != "preparing" {
		t.Fatal("did not request preview", m.screen)
	}
	next, _ = m.Update(centerScreenLoaded{id: m.screenID, body: "source Claude, destination Goose"})
	m = next.(center)
	if !strings.Contains(m.View(), "y Apply handoff") || !strings.Contains(m.View(), "source Claude, destination Goose") {
		t.Fatal("missing handoff preview", m.View())
	}
	if cmd := enter(); cmd != nil || m.screen.step != "preview" {
		t.Fatal("Enter must not apply or leave the preview")
	}
	key("y")
	if m.screen.step != "applying" {
		t.Fatal("apply key didn't use the reviewed handoff")
	}
}

func TestSessionDiscoveryPreservesLocalSelections(t *testing.T) {
	m := newCenter("", "", false)
	m.machines = []string{"arrakis"}
	a := centerRow{ID: "local-pane", Agent: "claude", SessionID: "shared", Host: "local", Status: "working", Title: "Local edit"}
	b := centerRow{ID: "remote-pane", Agent: "claude", SessionID: "shared", Host: "arrakis", Status: "waiting", Title: "Remote edit", remote: true}
	next, _ := m.Update(sessionSourceLoaded{source: "local/activity", rows: []centerRow{a}})
	m = next.(center)
	if !m.loading || m.selected() == nil || m.selected().ID != a.ID {
		t.Fatal("local results blocked on remote discovery")
	}
	m.selectionTouched = true
	next, _ = m.Update(sessionSourceLoaded{source: "arrakis/activity", rows: []centerRow{b}})
	m = next.(center)
	if len(m.rows()) != 2 || m.selected().Host != "local" {
		t.Fatal("remote discovery moved the selected conversation")
	}
	m.loadID++
	next, _ = m.Update(sessionSourceLoaded{source: "local/activity", rows: nil})
	if next.(center).selected().Host != "local" {
		t.Fatal("stale refresh removed a newer selection")
	}
}

func TestSessionReviewSectionsFitNarrowPanes(t *testing.T) {
	m := newCenter("", "", false)
	m.data.rows = []centerRow{{ID: "session", Agent: "codex", SessionID: "exact", Host: "arrakis", Status: "saved", remote: true}}
	next, _ := m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	m = next.(center)
	report := sessionReview{Messages: []reviewMessage{{Role: "user", Text: strings.Repeat("Context ", 120)}}, WorkingTree: reviewChanges{Source: "Git", Diff: "+fixture"}, TestsUnavailable: "No recorded tests"}
	next, _ = m.Update(centerScreenLoaded{id: m.screenID, sections: report.sections()})
	for _, size := range []tea.WindowSizeMsg{{Width: 110, Height: 30}, {Width: 37, Height: 12}, {Width: 12, Height: 7}} {
		next, _ = next.Update(size)
		for _, key := range []string{"3", "l", "1", "h"} {
			next, _ = next.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune(key)})
			view := next.View()
			for _, line := range strings.Split(view, "\n") {
				if cell.Width(line) > size.Width {
					t.Fatalf("review %v section %s overflows width: %q", size, key, line)
				}
			}
			if lines := strings.Count(view, "\n") + 1; lines > size.Height {
				t.Fatalf("review %v draws %d lines", size, lines)
			}
			if key == "3" && !strings.Contains(view, "+fixture") {
				t.Fatal("checkout tab missing its patch")
			}
		}
	}
}

func TestSavedSessionCanResumeAfterReadingItsTurn(t *testing.T) {
	row := centerRow{ID: "saved", SessionID: "thread", Host: "local", Agent: "codex", Repo: "/fixture", Status: "saved"}
	for _, status := range []string{"done", "working", "waiting"} {
		m := newCenter("", "", false)
		m.data.rows = []centerRow{row}
		m.pending[row.sessionKey()] = []observedMessage{{text: "queued follow-up"}}
		next, _ := m.Update(conversationLoaded{generation: m.generation, data: conversation{status: status}})
		m = next.(center)
		selected := m.selected()
		if selected.Status != "saved" || selected.canAttachSession() || !selected.canResumeSession() {
			t.Fatalf("recorded %s turn changed the saved session's actions: %+v", status, selected)
		}
		if _, remembered := m.observations[row.sessionKey()]; remembered {
			t.Fatal("saved turn would override the next live observation")
		}
		next, cmd := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("s")})
		if cmd == nil || !next.(center).opening {
			t.Fatalf("s did not request resume after reading a %s turn", status)
		}
	}
}

func TestLateHistoryKeepsDeliberatelySelectedSession(t *testing.T) {
	m := newCenter("", "", false)
	m.machines = []string{"arrakis"}
	row := centerRow{ID: "selected", SessionID: "selected", Agent: "claude", Host: "local", Status: "saved", Since: 1}
	first := row
	first.ID, first.SessionID, first.Since = "first", "first", 2
	next, _ := m.Update(sessionSourceLoaded{source: "local/native", rows: []centerRow{first, row}})
	next, _ = next.Update(tea.KeyMsg{Type: tea.KeyDown})
	var incoming []centerRow
	for i := range recentSessions {
		id := fmt.Sprintf("remote-%d", i)
		incoming = append(incoming, centerRow{ID: id, SessionID: id, Agent: "claude", Host: "arrakis", Status: "saved", Since: int64(i + 3), remote: true})
	}
	next, _ = next.Update(sessionSourceLoaded{source: "arrakis/native", rows: incoming})
	m = next.(center)
	if !m.allHistory || !sameCenterSelection(*m.selected(), row) {
		t.Fatal("late remote history displaced a local selection", m.selected())
	}
	next, _ = m.Update(tea.KeyMsg{Type: tea.KeyEnter})
	if !sameCenterSelection(next.(center).screen.row, row) {
		t.Fatal("Enter reviewed another conversation")
	}
}

func TestAtuinPickerUsesOnlySessionOwnerMachines(t *testing.T) {
	m := newCenter("", "", false)
	m.machines = []string{"arrakis"}
	hosted := centerRow{ID: "hosted", Host: "cloud", Agent: "codex", SessionID: "task-fixture", Status: "unknown", source: &provider.Manifest{Name: "hosted"}}
	for _, filter := range []string{"", "cloud"} {
		m.data.rows = []centerRow{hosted}
		m.machine = filter
		next, cmd := m.Update(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("b")})
		if cmd != nil || !strings.Contains(next.(center).message, "Atuin Threads") {
			t.Fatalf("provider filter %q dispatched a picker", filter)
		}
	}
	m.data.rows = nil
	if _, ok := m.threadsHost(); ok {
		t.Fatal("empty provider host filter allowed an SSH command")
	}
	m.machine = "arrakis"
	if host, ok := m.threadsHost(); !ok || host != "arrakis" {
		t.Fatal("configured SSH host unavailable", host)
	}
	m.machine = ""
	if host, ok := m.threadsHost(); !ok || host != "local" {
		t.Fatal("default local picker unavailable", host)
	}
}

func TestRefreshGapBetweenActivityAndNativeIndex(t *testing.T) {
	a := centerRow{ID: "pane-a", Host: "local", Agent: "claude", SessionID: "a", Repo: "/fixture", Title: "Conversation A", Status: "working"}
	b := centerRow{ID: "native-b", Host: "local", Agent: "claude", SessionID: "b", Repo: "/fixture", Title: "Conversation B", Status: "saved"}
	for _, tc := range []struct {
		name                string
		navigate, disappear bool
	}{{name: "restore"}, {name: "navigate elsewhere", navigate: true}, {name: "removed", disappear: true}} {
		t.Run(tc.name, func(t *testing.T) {
			m := newCenter("", "", false)
			m.machines = nil
			source := func(name string, rows ...centerRow) {
				next, _ := m.Update(sessionSourceLoaded{id: m.loadID, source: name, rows: rows})
				m = next.(center)
			}
			key := func(msg tea.KeyMsg) tea.Cmd { next, cmd := m.Update(msg); m = next.(center); return cmd }
			source("local/activity", a)
			source("local/native", b)
			for _, s := range []string{"tasks", "origin", "providers"} {
				source(s)
			}
			key(tea.KeyMsg{Type: tea.KeyUp})
			key(tea.KeyMsg{Type: tea.KeyRunes, Runes: []rune("r")})
			source("local/activity")
			for _, k := range []tea.KeyMsg{{Type: tea.KeyEnter}, {Type: tea.KeyRunes, Runes: []rune("a")}, {Type: tea.KeyRunes, Runes: []rune("s")}} {
				if cmd := key(k); cmd != nil || m.selected() != nil || m.screen.active() || m.opening {
					t.Fatalf("target action %s selected another conversation while refresh was pending", k.String())
				}
			}
			if tc.navigate {
				key(tea.KeyMsg{Type: tea.KeyDown})
			}
			source("providers")
			if tc.disappear {
				source("local/native", b)
			} else {
				saved := a
				saved.ID, saved.Status = "native-a", "saved"
				source("local/native", b, saved)
			}
			source("origin")
			source("tasks")
			if tc.disappear {
				if cmd := key(tea.KeyMsg{Type: tea.KeyEnter}); cmd != nil || m.selected() != nil {
					t.Fatal("disappearance selected another session")
				}
				key(tea.KeyMsg{Type: tea.KeyDown})
			}
			want := "a"
			if tc.navigate || tc.disappear {
				want = "b"
			}
			if got := m.selected(); got == nil || got.SessionID != want {
				t.Fatalf("want %q after refresh, got %+v", want, got)
			}
			key(tea.KeyMsg{Type: tea.KeyEnter})
			if m.screen.row.SessionID != want {
				t.Fatalf("Enter opened %q", m.screen.row.SessionID)
			}
		})
	}
}
