package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"unicode/utf8"

	"github.com/roshbhatia/go-utils/provider"
)

func TestSessionActionsUseExactRegistryArguments(t *testing.T) {
	bin := t.TempDir()
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	registry := `[{"name":"demo","command":"test-harness","available":true,"launch":{"startArgs":["session"],"resumeArgs":["resume","--id"],"continueArgs":["resume","--last"],"fullAccess":{"args":["--always-approve"]}}}]`
	if err := os.WriteFile(filepath.Join(bin, "agents"), []byte("#!/bin/sh\nprintf '%s' '"+registry+"'"), 0700); err != nil {
		t.Fatal(err)
	}
	repo := t.TempDir()
	row := centerRow{Host: "local", Agent: "demo", Repo: repo, SessionID: "thread-12", Status: "saved"}
	cmd, err := newSessionCommand("local", "demo", repo)
	if err != nil || cmd.Dir != repo || !slices.Equal(cmd.Args, []string{"test-harness", "session"}) {
		t.Fatalf("new: %#v %v", cmd, err)
	}
	cmd, err = attachSessionCommand(row, true)
	if err != nil || cmd.Dir != repo || !slices.Equal(cmd.Args, []string{"test-harness", "resume", "--id", "thread-12"}) {
		t.Fatalf("resume: %#v %v", cmd, err)
	}
	row.saved = "workspace-id"
	cmd, err = attachSessionCommand(row, true)
	if err != nil || !slices.Equal(cmd.Args, []string{"agent-workspace", "resume", "workspace-id", "--conversation", "thread-12"}) {
		t.Fatalf("saved workspace: %#v %v", cmd, err)
	}
	if _, err := attachSessionCommand(row, false); err == nil {
		t.Fatal("attach offered to start a saved session")
	}
	row.Status = "working"
	row.Address = "pane:" + strings.Repeat("a", 64) + ":1"
	cmd, err = attachSessionCommand(row, false)
	if err != nil || !slices.Equal(cmd.Args, []string{"agents", "attention", "--focus", row.Address, "--harness", "demo", "--session-id", "thread-12"}) {
		t.Fatalf("attach: %#v %v", cmd, err)
	}
	if _, err := attachSessionCommand(row, true); err == nil {
		t.Fatal("resume offered a second process for a live pane")
	}
	row.Status, row.Address, row.SessionID = "saved", "", "--last"
	if _, err := attachSessionCommand(row, true); err == nil {
		t.Fatal("resume accepted an option as a session ID")
	}
}

func TestSessionResumeChecksOpenCodeIdentity(t *testing.T) {
	bin := t.TempDir()
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "allowed")
	probe := `#!/bin/sh
[ "$1" = api ] && [ "$2" = session.get ] && [ "$3" = --param ] || exit 1
case "$4" in
  sessionID=ses_existing) echo '{"data":{"id":"ses_existing"}}' ;;
  sessionID=ses_replaced) echo '{"data":{"id":"ses_other"}}' ;;
  *) exit 1 ;;
esac
`
	if err := os.WriteFile(filepath.Join(bin, "opencode"), []byte(probe), 0700); err != nil {
		t.Fatal(err)
	}
	harness := sessionHarness{Name: "opencode", Command: "opencode", SessionProvider: "opencode-cli"}
	for _, id := range []string{"ses_existing", "ses_missing", "ses_replaced"} {
		row := centerRow{Host: "local", SessionID: id}
		if err := confirmNativeResume(row, harness); (err == nil) != (id == "ses_existing") {
			t.Fatalf("confirm %s: %v", id, err)
		}
	}
	for _, host := range []string{"-oProxyCommand=bad", "unconfigured"} {
		if _, err := nativeSessionCommand(host, "", "pwd", nil); err == nil {
			t.Fatalf("accepted host %q", host)
		}
	}
}

func TestSessionSSHArgumentsSurviveRemoteLoginShell(t *testing.T) {
	if _, err := exec.LookPath("nu"); err != nil {
		t.Skip("Nushell unavailable")
	}
	bin := t.TempDir()
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "remote")
	// Run ssh's remote command locally through Nu, the configured login shell.
	script := "#!/bin/sh\nfor last do :; done\nexec nu --no-config-file -c \"$last\"\n"
	if err := os.WriteFile(filepath.Join(bin, "ssh"), []byte(script), 0700); err != nil {
		t.Fatal(err)
	}
	repo := filepath.Join(t.TempDir(), "test's repo")
	if err := os.Mkdir(repo, 0700); err != nil {
		t.Fatal(err)
	}
	value := "literal ' $HOME $(false) \n --flag"
	cmd, err := nativeSessionCommand("remote", repo, "sh", []string{"-c", `printf '%s\n%s' "$PWD" "$1"`, "sh", value})
	if err != nil {
		t.Fatal(err)
	}
	out, err := cmd.CombinedOutput()
	reported, arg, _ := strings.Cut(string(out), "\n")
	gotDir, dirErr := os.Stat(reported)
	wantDir, wantErr := os.Stat(repo)
	if err != nil || dirErr != nil || wantErr != nil || !os.SameFile(gotDir, wantDir) || arg != value {
		t.Fatalf("got %q, %v", out, err)
	}
}

func TestSessionDirectProviderResume(t *testing.T) {
	dir := t.TempDir()
	binary := filepath.Join(dir, "provider")
	log := filepath.Join(dir, "request")
	t.Setenv("PROVIDER_REQUEST", log)
	script := "#!/bin/sh\ncat > \"$PROVIDER_REQUEST\"\nprintf '%s\\n' '{\"version\":\"provider/v1\",\"kind\":\"result\",\"requestId\":\"agent-center\",\"status\":\"ok\"}'\n"
	if err := os.WriteFile(binary, []byte(script), 0700); err != nil {
		t.Fatal(err)
	}
	m := provider.Manifest{Version: provider.Version, Name: "remote", Description: "Remote sessions", Command: []string{binary}, Actions: map[string]provider.Action{"agent-center.resume": {Description: "Resume on the provider"}}}
	row := centerRow{Host: "provider-host", SessionID: "owner-session", Status: "saved", source: &m}
	cmd, err := attachSessionCommand(row, true)
	if err != nil || cmd != nil {
		t.Fatalf("direct resume: %v, %v", cmd, err)
	}
	data, err := os.ReadFile(log)
	var request struct {
		Capability string
		Input      map[string]string
	}
	if err != nil || json.Unmarshal(data, &request) != nil || request.Capability != "agent-center.resume" || request.Input["session_id"] != row.SessionID {
		t.Fatalf("wrong native provider request %s, %v", data, err)
	}
}

func TestSessionResumeRequiresStrandsSnapshot(t *testing.T) {
	repo := t.TempDir()
	row := centerRow{Host: "local", Repo: repo, SessionID: "existing"}
	entry := sessionHarness{Name: "strands"}
	entry.Launch.IndexedResumeArgs = []string{"--set", "session.dir=.agent/sessions", "--session", "on", "--session-id"}
	if err := confirmNativeResume(row, entry); err == nil {
		t.Fatal("an empty project could create a new Strands session")
	}
	dir := filepath.Join(repo, ".agent", "sessions", row.SessionID, "scopes", "agent", "cli", "snapshots")
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "snapshot_latest.json"), []byte(`{"data":{"messages":[]}}`), 0600); err != nil {
		t.Fatal(err)
	}
	if err := confirmNativeResume(row, entry); err != nil {
		t.Fatal(err)
	}
}

func FuzzRemoteSessionArg(f *testing.F) {
	if _, err := exec.LookPath("nu"); err != nil {
		f.Skip("Nushell unavailable")
	}
	f.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "test-owner")
	for _, seed := range []string{"", "--last", "' \" $HOME `id`", "A\nB\rC\tD\x1bE", "日本語", "null\x00byte", "\xff"} {
		f.Add(seed)
	}
	f.Fuzz(func(t *testing.T, arg string) {
		if len(arg) > 1024 {
			t.Skip()
		}
		cmd, err := nativeSessionCommand("test-owner", "", "printf", []string{"%s", arg})
		if strings.ContainsRune(arg, 0) || !utf8.ValidString(arg) {
			if err == nil {
				t.Fatal("remote transport accepted an unrepresentable argument")
			}
			return
		}
		if err != nil {
			t.Fatal(err)
		}
		// Execute only the generated remote command through the login parser.
		// printf receives a fixed format string, so every byte of arg is data.
		out, err := exec.Command("nu", "--no-config-file", "-c", cmd.Args[len(cmd.Args)-1]).Output()
		if err != nil || string(out) != arg {
			t.Fatalf("remote argument %q became %q: %v", arg, out, err)
		}
	})
}
