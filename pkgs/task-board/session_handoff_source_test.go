package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func handoffPersonalFixture(t *testing.T, name string) string {
	t.Helper()
	dir := filepath.Join(os.Getenv("HOME"), "github", "personal", "person", name)
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	for _, args := range [][]string{
		{"init", "-q"},
		{"remote", "add", "origin", "https://github.com/person/" + name + ".git"},
		{"-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-qm", "fixture"},
	} {
		if b, err := exec.Command("git", append([]string{"-C", dir}, args...)...).CombinedOutput(); err != nil {
			t.Fatal(err, string(b))
		}
	}
	dir, err := filepath.EvalSymlinks(dir)
	if err != nil {
		t.Fatal(err)
	}
	return dir
}

func handoffFixtureExecutable(t *testing.T, path, script string) {
	t.Helper()
	handoffFixtureFile(t, path, "#!/bin/sh\n"+script)
	if err := os.Chmod(path, 0700); err != nil {
		t.Fatal(err)
	}
}

func TestHandoffChecksNativeOwnerBeforeReview(t *testing.T) {
	row, _ := handoffFixture(t)
	approved := handoffPersonalFixture(t, "one")
	other := handoffPersonalFixture(t, "two")
	bin := t.TempDir()
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	handoffFixtureExecutable(t, filepath.Join(bin, "agents"), `cat "$AUDIT_INDEX"`)
	handoffFixtureExecutable(t, filepath.Join(bin, "atuin"), `printf '[]'`)
	index := filepath.Join(bin, "index.json")
	t.Setenv("AUDIT_INDEX", index)
	payload, _ := json.Marshal(map[string]any{"schema": "sysinit.native-sessions/v1", "sessions": []map[string]string{{"harness": "claude", "id": row.SessionID, "cwd": approved}}})
	handoffFixtureFile(t, index, string(payload))
	p := handoffSourceRequest{Harness: row.Agent, ID: row.SessionID, Checkout: other}
	if _, err := reviewTransferableSource(p); err == nil || !strings.Contains(err.Error(), "different or unavailable worktree") {
		t.Fatalf("different native owner accepted: %v", err)
	}
	p.Checkout = approved
	h, err := reviewTransferableSource(p)
	if err != nil || len(h.Messages) != 2 || h.SourceMachine == "" || h.Repository != "person/one" {
		t.Fatalf("approved source did not produce the expected preview: %#v %v", h, err)
	}
}

func TestHandoffRemoteAliasStillCrossesController(t *testing.T) {
	row, _ := handoffFixture(t)
	t.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "fixture")
	row.Host, row.Area = "fixture", "work"
	if _, err := handoffSession(row, "fixture", "claude", false); err == nil || !strings.Contains(err.Error(), "personal session") {
		t.Fatalf("remote protected row reached the destination: %v", err)
	}
	if _, err := handoffSession(row, "fixture", "claude", true); err == nil || !strings.Contains(err.Error(), "digest") {
		t.Fatalf("remote transfer accepted direct apply: %v", err)
	}
}

func TestHandoffReceiverChecksDestinationRevisionAndRebasesSource(t *testing.T) {
	row, _ := handoffFixture(t)
	repo := handoffPersonalFixture(t, "destination")
	rel := "github/personal/person/destination"
	h := sessionHandoff{Controller: "source-fixture", SourceMachine: "source-fixture", Source: sessionRefFor(row), Target: "dest-fixture", Harness: "claude", Mode: "brief", Repository: "person/destination", Checkout: rel, DestinationCheckout: repo}
	d, err := handoffDestination("local", h)
	if err != nil || d.Revision == "" {
		t.Fatalf("missing destination revision: %#v %v", d, err)
	}
	h.TargetMachine, h.DestinationRevision = d.Machine, d.Revision
	h.Digest = handoffDigest(h)
	if b, err := exec.Command("git", "-C", repo, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-qm", "next").CombinedOutput(); err != nil {
		t.Fatal(err, string(b))
	}
	if _, err := receiveHandoff(h); err == nil || !strings.Contains(err.Error(), "revision") {
		t.Fatalf("accepted changed destination HEAD: %v", err)
	}
	d, err = handoffDestination("local", h)
	if err != nil {
		t.Fatal(err)
	}
	h.DestinationRevision = d.Revision
	h.Digest = handoffDigest(h)
	if _, err := receiveHandoff(h); err != nil {
		t.Fatal(err)
	}
	got, err := listHandoffs()
	if err != nil || len(got) != 1 || got[0].Source != "session/source-fixture/claude/"+row.SessionID || got[0].Target != "local" {
		t.Fatalf("wrong receiver-local lineage: %#v %v", got, err)
	}
}

func TestHandoffToolOnlyNativeUsesProvenCapture(t *testing.T) {
	row, _ := handoffFixture(t)
	row.Agent = "codex"
	repo := handoffPersonalFixture(t, "demo")
	bin := t.TempDir()
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	handoffFixtureExecutable(t, filepath.Join(bin, "agents"), `cat "$AUDIT_INDEX"`)
	handoffFixtureExecutable(t, filepath.Join(bin, "atuin"), `case "$2" in list) cat "$AUDIT_LIST";; show) cat "$AUDIT_SHOW";; *) exit 1;; esac`)
	write := func(key string, value any) {
		p := filepath.Join(bin, key)
		data, e := json.Marshal(value)
		if e != nil {
			t.Fatal(e)
		}
		handoffFixtureFile(t, p, string(data))
		t.Setenv(key, p)
	}
	write("AUDIT_INDEX", map[string]any{"schema": "sysinit.native-sessions/v1", "sessions": []map[string]string{{"harness": row.Agent, "id": row.SessionID, "cwd": repo}}})
	capture := capturedThread{ID: row.SessionID, Harness: row.Agent, Directory: repo, Capture: strings.Repeat("1", 32)}
	write("AUDIT_LIST", []capturedThread{capture})
	write("AUDIT_SHOW", map[string]any{"session": capture, "messages": []any{map[string]any{"role": "user", "content": []map[string]string{{"type": "text", "text": "Synthetic visible request"}}}}})
	store := filepath.Join(bin, "codex")
	t.Setenv("CODEX_HOME", store)
	handoffFixtureFile(t, filepath.Join(store, "sessions", "2026", "12", "15", "rollout-demo-"+row.SessionID+".jsonl"), `{"type":"response_item","payload":{"type":"function_call","name":"exec_command","arguments":"{\"cmd\":\"private-tool-value\"}"}}`)
	h, e := reviewTransferableSource(handoffSourceRequest{Harness: row.Agent, ID: row.SessionID, Checkout: repo})
	if e != nil || h.Evidence != "Atuin capture" || len(h.Messages) != 1 || h.Messages[0].Text != "Synthetic visible request" || strings.Contains(h.String(), "private-tool-value") {
		t.Fatalf("invalid capture fallback: %#v %v", h, e)
	}
}

func TestHandoffRemoteSourceProtocol(t *testing.T) {
	if os.Getenv("SYSINIT_HANDOFF_TEST_RECEIVER") == "1" {
		if err := receiveSessionHandoffCLI(); err != nil {
			t.Fatal(err)
		}
		os.Exit(0)
	}
	row, _ := handoffFixture(t)
	repo := handoffPersonalFixture(t, "demo")
	bin := t.TempDir()
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "source-fixture")
	t.Setenv("TEST_RECEIVER_BINARY", os.Args[0])
	log := filepath.Join(bin, "requests")
	t.Setenv("TEST_RECEIVER_LOG", log)
	handoffFixtureExecutable(t, filepath.Join(bin, "ssh"), `case "$*" in
  *"task-board --receive-session-handoff") ;;
  *) exit 1;;
esac
request=$(cat)
echo "$request" | jq -r '.operation // "receive"' >> "$TEST_RECEIVER_LOG"
printf '%s' "$request" | SYSINIT_HANDOFF_TEST_RECEIVER=1 "$TEST_RECEIVER_BINARY" -test.run '^TestHandoffRemoteSourceProtocol$'`)
	handoffFixtureExecutable(t, filepath.Join(bin, "agents"), `cat "$TEST_SOURCE_INDEX"`)
	index := filepath.Join(bin, "index.json")
	t.Setenv("TEST_SOURCE_INDEX", index)
	data, _ := json.Marshal(map[string]any{"schema": "sysinit.native-sessions/v1", "sessions": []map[string]string{{"harness": "claude", "id": row.SessionID, "cwd": repo}}})
	handoffFixtureFile(t, index, string(data))
	row.Host, row.Repo = "source-fixture", repo
	h, err := handoffSession(row, "source-fixture", "claude", false)
	if err != nil || h.DestinationRevision == "" || h.SourceCheckout != repo || len(h.Messages) != 2 {
		t.Fatalf("unexpected preview: %#v %v", h, err)
	}
	result, err := applyHandoffPreview(row, h)
	if err != nil || result.Digest != h.Digest || result.Completed == "" {
		t.Fatalf("remote apply: %#v %v", result, err)
	}
	raw, err := os.ReadFile(log)
	if err != nil || string(raw) != "preview-source\ninspect\npreview-source\ninspect\nreceive\n" {
		t.Fatalf("unexpected transport: %q %v", raw, err)
	}
}
