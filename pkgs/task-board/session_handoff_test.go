package main

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func handoffFixtureFile(t *testing.T, path, text string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(text), 0600); err != nil {
		t.Fatal(err)
	}
}

func handoffFixture(t *testing.T) (centerRow, string) {
	t.Helper()
	home := t.TempDir()
	for key, dir := range map[string]string{"HOME": "", "XDG_STATE_HOME": "state", "XDG_CONFIG_HOME": "config", "XDG_DATA_HOME": "data", "XDG_CACHE_HOME": "cache", "CLAUDE_CONFIG_DIR": "claude"} {
		t.Setenv(key, filepath.Join(home, dir))
	}
	const registry = `{"agents":[{"name":"goose","command":"goose","sessionProvider":"goose-cli"},{"name":"claude","command":"sh"}],"localOnlyRepositories":["work/*","person/overlay"]}`
	handoffFixtureFile(t, filepath.Join(home, "config", "sysinit", "agents.json"), registry)
	const id = "10000000-1111-2222-3333-444444444444"
	file := filepath.Join(home, "claude", "projects", "repo", id+".jsonl")
	const transcript = `{"type":"user","message":{"role":"user","content":"Which checks passed?"}}
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"The fixture passed."},{"type":"thinking","thinking":"private tool context"}]}}
`
	handoffFixtureFile(t, file, transcript)
	return centerRow{Agent: "claude", Host: "local", Repo: home, SessionID: id, Status: "saved"}, file
}

// Applies a preview the way a reviewer does: only while it still matches.
func applyHandoffPreview(row centerRow, preview sessionHandoff) (sessionHandoff, error) {
	current, err := handoffSession(row, preview.Target, preview.Harness, false)
	if err != nil {
		return current, err
	}
	if preview.Digest == "" || current.Digest != preview.Digest {
		return current, errors.New("handoff changed since preview; review the new preview before applying")
	}
	return dispatchHandoff(current)
}

func TestHandoffPreviewAndBrief(t *testing.T) {
	row, transcript := handoffFixture(t)
	h, err := handoffSession(row, "local", "claude", false)
	if err != nil {
		t.Fatal(err)
	}
	if h.Mode != "brief" || len(h.Messages) != 2 || h.Digest == "" || strings.Contains(h.String(), "private tool context") {
		t.Fatalf("unexpected preview: %#v", h)
	}
	dir, err := handoffStateDir()
	if err != nil {
		t.Fatal(err)
	}
	if _, err = os.Stat(dir); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("preview wrote state: %v", err)
	}
	handoffFixtureFile(t, transcript, `{"type":"user","message":{"role":"user","content":"A new request."}}`)
	if _, err = applyHandoffPreview(row, h); err == nil {
		t.Fatal("stale preview applied")
	}
	h, err = handoffSession(row, "local", "claude", true)
	if err != nil {
		t.Fatal(err)
	}
	packet, err := os.ReadFile(h.PacketPath)
	if err != nil || !strings.Contains(string(packet), "A new request.") || h.DestinationID != "" {
		t.Fatalf("unexpected brief: %v, %s", err, packet)
	}
	info, err := os.Stat(h.PacketPath)
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatalf("brief mode: %v %v", info, err)
	}
	again, err := handoffSession(row, "local", "claude", true)
	if err != nil || again.Completed != h.Completed {
		t.Fatalf("duplicate handoff: %#v %v", again, err)
	}
	list, err := listHandoffs()
	if err != nil || len(list) != 1 || list[0].Source != sessionRefFor(row) {
		t.Fatalf("missing receipt: %#v, %v", list, err)
	}
}

func TestHandoffNativeGooseRoundTrip(t *testing.T) {
	if _, err := exec.LookPath("goose"); err != nil {
		t.Skip("Goose CLI unavailable")
	}
	row, _ := handoffFixture(t)
	h, err := handoffSession(row, "local", "goose", false)
	if err != nil {
		t.Fatal(err)
	}
	expected := []reviewMessage{{Role: "user", Text: "Which checks passed?"}, {Role: "assistant", Text: "The fixture passed."}}
	if h.Mode != "goose-import" || !reflect.DeepEqual(h.Messages, expected) {
		t.Fatalf("unexpected import preview: %#v", h)
	}
	result, err := applyHandoffPreview(row, h)
	if err != nil {
		t.Fatal(err)
	}
	rows := savedHandoffRows()
	if len(rows) != 1 || result.DestinationID == "" || rows[0].SessionID != result.DestinationID || sessionRefFor(rows[0]) != result.ResultRef {
		t.Fatalf("destination lineage missing: %#v", result)
	}
	r, err := reviewSession(rows[0])
	if err != nil || r.Source != "Goose session export" || !reflect.DeepEqual(r.Messages, expected) {
		t.Fatalf("native Goose review: %v %#v", err, r)
	}
	again, err := applyHandoffPreview(row, h)
	if err != nil || again.DestinationID != result.DestinationID {
		t.Fatalf("retried import duplicated: %#v, %v", again, err)
	}
}

func TestHandoffPersonalRepository(t *testing.T) {
	row, _ := handoffFixture(t)
	home := os.Getenv("HOME")
	root := filepath.Join(home, "github", "personal", "person", "demo")
	if err := os.MkdirAll(root, 0700); err != nil {
		t.Fatal(err)
	}
	run := func(args ...string) {
		t.Helper()
		cmd := exec.Command("git", append([]string{"-C", root}, args...)...)
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%s: %s", err, out)
		}
	}
	run("init", "-q")
	run("remote", "add", "origin", "git@github.com:person/demo.git")
	run("-c", "user.name=Fixture", "-c", "user.email=fixture@example.org", "-c", "commit.gpgsign=false", "commit", "-qm", "initial", "--allow-empty")
	linked := filepath.Join(home, "linked")
	run("worktree", "add", "-q", "--detach", linked)
	row.Repo = linked
	slug, relative, err := handoffPersonalRepository(row)
	if err != nil || slug != "person/demo" || relative != "github/personal/person/demo" {
		t.Fatalf("personal worktree rejected: %q %q %v", slug, relative, err)
	}
	policy := filepath.Join(home, "config", "sysinit", "agents.json")
	handoffFixtureFile(t, policy, `{"localOnlyRepositories":["PERSON/*"]}`)
	if _, _, err = handoffPersonalRepository(row); err == nil {
		t.Fatal("local-only origin accepted")
	}
	handoffFixtureFile(t, policy, `{"localOnlyRepositories":[]}`)
	run("remote", "set-url", "origin", "git@github.com:someone/demo.git")
	if _, _, err = handoffPersonalRepository(row); err == nil {
		t.Fatal("unrelated origin accepted")
	}
}

func TestHandoffRejectsForgedReceipt(t *testing.T) {
	row, _ := handoffFixture(t)
	h, err := handoffSession(row, "local", "claude", false)
	if err != nil {
		t.Fatal(err)
	}
	h.DestinationID = "fake"
	if _, err = receiveHandoff(h); err == nil {
		t.Fatal("accepted supplied destination")
	}
	h.Digest = handoffDigest(h)
	if _, err = receiveHandoff(h); err == nil {
		t.Fatal("accepted result fields in preview")
	}
}

func TestHandoffChecksReceivingHarnessAndCheckout(t *testing.T) {
	row, _ := handoffFixture(t)
	catalog := filepath.Join(os.Getenv("XDG_CONFIG_HOME"), "sysinit", "agents.json")
	plan, err := handoffSession(row, "local", "claude", false)
	if err != nil {
		t.Fatal(err)
	}
	plan.TargetMachine = "somewhere-else"
	plan.Digest = handoffDigest(plan)
	if _, err = receiveHandoff(plan); err == nil || !strings.Contains(err.Error(), "machine differs") {
		t.Fatalf("changed receiver accepted: %v", err)
	}
	handoffFixtureFile(t, catalog, `{"agents":[{"name":"claude","command":"absent-fixture-987"}],"localOnlyRepositories":[]}`)
	if _, err = handoffSession(row, "local", "claude", false); err == nil || !strings.Contains(err.Error(), "unavailable") {
		t.Fatalf("unavailable target accepted: %v", err)
	}
	handoffFixtureFile(t, catalog, `{"agents":[{"name":"claude","command":"sh"}],"localOnlyRepositories":[]}`)
	probe := handoffProbe{Harness: "claude", Repository: "person/demo", Checkout: "github/personal/person/demo"}
	dir := filepath.Join(os.Getenv("HOME"), probe.Checkout)
	if err = os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	for _, args := range [][]string{{"init", "-q"}, {"remote", "add", "origin", "https://github.com/person/different.git"}} {
		if b, err := exec.Command("git", append([]string{"-C", dir}, args...)...).CombinedOutput(); err != nil {
			t.Fatalf("%s: %s", err, b)
		}
	}
	if _, err = probeLocalHandoff(probe); err == nil || !strings.Contains(err.Error(), "must have origin") {
		t.Fatalf("unrelated checkout accepted: %v", err)
	}
}

func TestHandoffRecoveredReceiverReceipt(t *testing.T) {
	row, _ := handoffFixture(t)
	plan, err := handoffSession(row, "local", "claude", false)
	if err != nil {
		t.Fatal(err)
	}
	// The receiver completed but the controller lost its connection before recording it.
	first, err := receiveHandoff(plan)
	if err != nil {
		t.Fatal(err)
	}
	resumed, err := dispatchHandoff(plan)
	if err != nil {
		t.Fatal(err)
	}
	if first.Completed != resumed.Completed || first.PacketPath != resumed.PacketPath || !reflect.DeepEqual(resumed.ContinueCommand, []string{"agents", "new", "claude", "--host", "local", "--repo", plan.DestinationCheckout}) {
		t.Fatalf("unexpected recovered receipt: %#v", resumed)
	}
}

func TestHandoffRejectsUnrelatedCachedReceipt(t *testing.T) {
	row, _ := handoffFixture(t)
	plan, err := handoffSession(row, "local", "claude", false)
	if err != nil {
		t.Fatal(err)
	}
	receipt, err := receiveHandoff(plan)
	if err != nil {
		t.Fatal(err)
	}
	receipt.Source = "session/local/claude/unrelated"
	record := filepath.Join(filepath.Dir(receipt.PacketPath), "result.json")
	if err = writeHandoffReceipt(record, receipt); err != nil {
		t.Fatal(err)
	}
	if _, err = dispatchHandoff(plan); err == nil || !strings.Contains(err.Error(), "receipt does not match") {
		t.Fatalf("accepted unrelated cached result: %v", err)
	}
}
