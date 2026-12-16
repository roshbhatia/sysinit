package main

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/roshbhatia/go-utils/provider"
)

func TestSessionInventoryMergesOnlyEvidenceForSameOwner(t *testing.T) {
	source := &provider.Manifest{Name: "devbox"}
	saved := centerRow{Host: "local", Agent: "claude", SessionID: "abc/def#1", Status: "saved", capture: "capture", saved: "workspace", nativePath: "native-file", Since: 3}
	live := centerRow{Host: "local", Agent: "claude", SessionID: saved.SessionID, Status: "working", Address: "pane:" + strings.Repeat("a", 64) + ":4", Since: 2}
	remote := saved
	remote.Host = "arrakis"
	other := saved
	other.Agent = "goose"
	box := saved
	box.source = source
	place := centerRow{Host: "box", source: source, ID: "devbox:browse"}
	rows := mergeSessionRows([]centerRow{saved, remote, other, box, place, live})
	if len(rows) != 5 {
		t.Fatalf("got %d rows", len(rows))
	}
	if merged := rows[0]; merged.Status != "working" || merged.Address != live.Address || merged.capture != saved.capture || merged.saved != saved.saved || merged.nativePath != "native-file" {
		t.Fatal(merged)
	}
	refs := []string{sessionRefFor(rows[0]), sessionRefFor(rows[1]), sessionRefFor(rows[2]), sessionRefFor(rows[3]), sessionRefFor(rows[4])}
	expected := []string{"session/local/claude/abc%2Fdef%231", "session/arrakis/claude/abc%2Fdef%231", "session/local/goose/abc%2Fdef%231", "provider/devbox/local/claude/abc%2Fdef%231", ""}
	if !slices.Equal(refs, expected) {
		t.Fatal(refs)
	}
	live.SessionID = ""
	if ref := sessionRefFor(live); !strings.HasPrefix(ref, "pane/local/claude/pane:") {
		t.Fatal(ref)
	}
}

func TestSessionRefRejectsUnknownHostBeforeDiscovery(t *testing.T) {
	t.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "fixture")
	for _, ref := range []string{"session/unregistered/codex/one", "session/fake%2Fhost/codex/one", "session/local/codex/", "session/local/codex/abc/def", "provider/a/b/c/%zz"} {
		if _, err := resolveSessionRef(ref); err == nil {
			t.Fatalf("accepted %q", ref)
		}
	}
}

func TestSessionRepoFilterUsesGitIdentityAcrossHosts(t *testing.T) {
	base := t.TempDir()
	makeRepo := func(name, origin string) string {
		t.Helper()
		p := filepath.Join(base, name)
		if _, _, err := runCommand("git", "init", "-q", p); err != nil {
			t.Fatal(err)
		}
		if _, _, err := runCommand("git", "-C", p, "remote", "add", "origin", origin); err != nil {
			t.Fatal(err)
		}
		return p
	}
	local := makeRepo("local/src", "git@example.test:org/example.git")
	remote := makeRepo("other home/src", "https://example.test/org/example")
	unrelated := makeRepo("local/src/nested", "git@example.test:other/example.git")
	sub := filepath.Join(local, "accounting")
	if err := os.Mkdir(sub, 0700); err != nil {
		t.Fatal(err)
	}
	fakeBin := filepath.Join(base, "bin")
	if err := os.Mkdir(fakeBin, 0700); err != nil {
		t.Fatal(err)
	}
	// Run the remote read locally with the same stdin and quoting as ssh sh -s.
	if err := os.WriteFile(filepath.Join(fakeBin, "ssh"), []byte("#!/bin/sh\nexec sh -s\n"), 0700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", fakeBin+string(os.PathListSeparator)+os.Getenv("PATH"))
	rows := []centerRow{
		{ID: "same", Host: "local", Repo: sub},
		{ID: "nested", Host: "local", Repo: unrelated},
		{ID: "remote", Host: "arrakis", Repo: remote},
		{ID: "remote-other", Host: "arrakis", Repo: unrelated},
		{ID: "guest", Host: "arrakis", Repo: remote, source: &provider.Manifest{Name: "devbox"}},
		{ID: "hosted", Host: "cloud", Repo: local, source: &provider.Manifest{Name: "hosted"}},
	}
	selected, diagnostics := sessionsInRepo(sub, rows)
	if len(diagnostics) > 0 {
		t.Fatal(diagnostics)
	}
	var ids []string
	for _, r := range selected {
		ids = append(ids, r.ID)
	}
	slices.Sort(ids)
	if !slices.Equal(ids, []string{"hosted", "remote", "same"}) {
		t.Fatal(ids)
	}
}

func FuzzSessionRefRoundTrip(f *testing.F) {
	f.Add("local", "claude", "a/b#c?d%20")
	f.Add("local", "pi", "custom")
	f.Add("arrakis", "codex", "日本語 / $(echo hello)\n")
	f.Fuzz(func(t *testing.T, host, agent, id string) {
		if host == "" || agent == "" || id == "" {
			t.Skip()
		}
		const dir = "/sample checkout"
		ref := sessionRefFor(centerRow{Host: host, Agent: agent, SessionID: id, Repo: dir})
		expected := []string{"session", host, agent, id}
		if checkoutScopedHarness(agent) {
			expected = append(expected, dir)
		}
		parts, err := parseSessionRef(ref)
		if err != nil || !slices.Equal(parts, expected) {
			t.Fatalf("session ref %q decoded to %q, err %v", ref, parts, err)
		}
	})
}

func TestDiscoveryCommandBoundsInheritedPipes(t *testing.T) {
	// The shell exits immediately but its child keeps both output pipes open.
	// os/exec's context deadline alone does not bound Wait in this case.
	_, _, err := runCommand("sh", "-c", "sleep 2 &")
	if !errors.Is(err, exec.ErrWaitDelay) {
		t.Fatalf("expected pipe timeout, got %v", err)
	}
}

func TestSameNativeIDInTwoCheckoutsRemainsTwoConversations(t *testing.T) {
	withCheckoutScopedHarnesses(t)
	for _, agent := range []string{"pi", "strands"} {
		threads := []capturedThread{
			{Host: "host", Harness: agent, ID: "build", Capture: "a", Directory: "/work/first"},
			{Host: "host", Harness: agent, ID: "build", Capture: "b", Directory: "/personal/second"},
		}
		captures := addCapturedThreads(nil, threads, "host", "/home/test", "local")
		rows := mergeSessionRows(append(captures, centerRow{Host: "local", Agent: agent, SessionID: "build", Status: "saved", Repo: "/work/first", nativePath: "/work/first/native"}))
		if len(rows) != 2 || rows[0].capture != "a" || rows[0].nativePath == "" || rows[1].capture != "b" || sessionRefFor(rows[0]) == sessionRefFor(rows[1]) {
			t.Fatal(rows)
		}
		if _, err := parseSessionRef("session/local/" + agent + "/build"); err == nil {
			t.Fatal("accepted an unqualified project-local ID")
		}
		for _, row := range rows {
			parts, err := parseSessionRef(sessionRefFor(row))
			if err != nil || len(parts) != 5 || parts[4] != row.checkout() {
				t.Fatalf("unexpected store locator %v: %v", parts, err)
			}
		}
	}
}

func TestResolveOnlyQueriesNamedHarness(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_STATE_HOME", dir)
	t.Setenv("XDG_CONFIG_HOME", dir)
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	commands := map[string]string{
		"agent-workspace": "echo '[]'", "atuin": "echo '[]'",
		"agents": `case "$*" in
  'attention --json') echo '{"hosts":[{"host":"local","state":"fresh"}]}' ;;
  'native-index --harness=goose --id=abc') echo '{"schema":"sysinit.native-sessions/v1","sessions":[{"harness":"goose","id":"abc","cwd":"/tmp/repo"}]}' ;;
  *) echo "unexpected discovery: $*" >&2; exit 9 ;;
esac`}
	for name, body := range commands {
		if err := os.WriteFile(filepath.Join(dir, name), []byte("#!/bin/sh\n"+body+"\n"), 0700); err != nil {
			t.Fatal(err)
		}
	}
	row, err := resolveSessionRef("session/local/goose/abc")
	if err != nil || row.checkout() != "/tmp/repo" {
		t.Fatal(row, err)
	}
}
