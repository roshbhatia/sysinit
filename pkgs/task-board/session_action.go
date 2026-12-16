package main

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"unicode/utf8"
)

// Read launch arguments and availability from the machine that will run them.
type sessionHarness struct {
	Name            string
	Label           string
	Command         string
	SessionProvider string
	Available       bool
	Launch          struct {
		StartArgs         []string
		ResumeArgs        []string
		IndexedResumeArgs []string
	}
}

func configuredSessionHost(host string) bool {
	return host == "local" || (hostAlias.MatchString(host) && slices.Contains(centerHosts(), host))
}

func sessionHarnesses(host string) ([]sessionHarness, error) {
	if !configuredSessionHost(host) {
		return nil, fmt.Errorf("unknown session host %q", host)
	}
	return readAtJSON[[]sessionHarness](host, "agents", "list", "--all", "--details")
}

func findSessionHarness(host, name string) (sessionHarness, error) {
	harnesses, err := sessionHarnesses(host)
	if err != nil {
		return sessionHarness{}, fmt.Errorf("read harnesses on %s: %w", host, err)
	}
	for _, harness := range harnesses {
		if harness.Name == name {
			if !harness.Available || harness.Command == "" {
				return sessionHarness{}, fmt.Errorf("%s is unavailable on %s", name, host)
			}
			return harness, nil
		}
	}
	return sessionHarness{}, fmt.Errorf("no registered harness %q on %s", name, host)
}

func (row centerRow) canAttachSession() bool {
	if row.source != nil {
		return row.hasTerminalProvider() && row.Terminal.Attach != "" && row.Status != "offline"
	}
	return row.attachable()
}

var nativeSessionID = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9._:-]*$`)

func (row centerRow) canResumeSession() bool {
	if row.Status == "offline" {
		return false
	}
	if row.source != nil {
		_, direct := row.source.Actions["agent-center.resume"]
		return (row.hasTerminalProvider() && row.Terminal.Resume != "") || (direct && row.SessionID != "" && !row.canAttachSession())
	}
	return row.Status == "saved" && row.Agent != "" && nativeSessionID.MatchString(row.SessionID) && filepath.IsAbs(row.checkout())
}

// Both reading and focusing must resolve the same live address and owner.
func sessionPaneArgs(row centerRow, action string) []string {
	args := []string{"attention", action, row.Address, "--harness", row.Agent, "--session-id", row.SessionID}
	if checkoutScopedHarness(row.Agent) && filepath.IsAbs(row.checkout()) {
		args = append(args, "--checkout", filepath.Clean(row.checkout()))
	}
	if row.Host != "local" {
		args = append(args, row.Host)
	}
	return args
}

func attachSessionCommand(row centerRow, resume bool) (*exec.Cmd, error) {
	if resume && !row.canResumeSession() {
		return nil, errors.New("resume requires a saved session with an exact native ID and checkout")
	}
	if !resume && !row.canAttachSession() {
		return nil, errors.New("no running terminal to attach to for this session")
	}
	if row.source != nil {
		id := row.Terminal.Attach
		if resume {
			id = row.Terminal.Resume
			if !row.hasTerminalProvider() || id == "" {
				_, err := invokeSessionProvider(row, "resume", nil)
				return nil, err // This provider owns the running process.
			}
		}
		result, err := invokeCenterProvider(*row.source, "terminal", map[string]string{"id": id})
		if err != nil {
			return nil, err
		}
		var argv []string
		if json.Unmarshal(result, &argv) != nil || len(argv) == 0 || argv[0] == "" {
			return nil, errors.New("provider returned an invalid terminal command")
		}
		return exec.Command(argv[0], argv[1:]...), nil
	}
	if !configuredSessionHost(row.Host) {
		return nil, fmt.Errorf("unknown session host %q", row.Host)
	}
	if !resume {
		return exec.Command("agents", sessionPaneArgs(row, "--focus")...), nil
	}
	harness, err := findSessionHarness(row.Host, row.Agent)
	if err != nil {
		return nil, err
	}
	resumeArgs := harness.Launch.ResumeArgs
	if len(harness.Launch.IndexedResumeArgs) > 0 {
		resumeArgs = harness.Launch.IndexedResumeArgs
	}
	if len(resumeArgs) == 0 {
		return nil, fmt.Errorf("%s has no registered exact resume command", row.Agent)
	}
	if harness.SessionProvider == "pi-jsonl" && row.nativePath == "" {
		located, err := resolveNativeSession(row.Host, row.Agent, row.SessionID, row.checkout())
		if err != nil {
			return nil, err
		}
		row.nativePath = located.nativePath
	}
	if err := confirmNativeResume(row, harness); err != nil {
		return nil, err
	}
	if row.Host == "local" && row.saved != "" && len(harness.Launch.IndexedResumeArgs) == 0 {
		return exec.Command("agent-workspace", "resume", row.saved, "--conversation", row.SessionID), nil
	}
	native := row.SessionID
	if harness.SessionProvider == "pi-jsonl" && filepath.IsAbs(row.nativePath) {
		native = row.nativePath
	}
	return nativeSessionCommand(row.Host, row.checkout(), harness.Command, append(slices.Clone(resumeArgs), native))
}

func confirmNativeResume(row centerRow, harness sessionHarness) error {
	switch {
	case harness.SessionProvider == "opencode-cli":
		// --session creates a new conversation when the given ID is missing.
		info, err := readAtJSON[struct{ Data struct{ ID string } }](row.Host, harness.Command, "api", "session.get", "--param", "sessionID="+row.SessionID)
		if err != nil {
			return fmt.Errorf("look up OpenCode session %q on %s: %w", row.SessionID, row.Host, err)
		}
		if info.Data.ID != row.SessionID {
			return fmt.Errorf("OpenCode could not confirm session %q on %s", row.SessionID, row.Host)
		}
	case harness.SessionProvider == "pi-jsonl":
		if !filepath.IsAbs(row.nativePath) {
			return fmt.Errorf("no saved Pi session file for %q", row.SessionID)
		}
		header, err := readAtJSON[struct{ Type, ID string }](row.Host, "head", "-n", "1", "--", row.nativePath)
		if err != nil || header.Type != "session" || header.ID != row.SessionID {
			return fmt.Errorf("could not confirm Pi session %q in its saved file", row.SessionID)
		}
	case harness.Name == "strands":
		if len(harness.Launch.IndexedResumeArgs) == 0 {
			return fmt.Errorf("update the harness registry on %s to resume the exact Strands snapshot", row.Host)
		}
		// --session-id can also start a fresh thread. Require the saved snapshot
		// used by the native picker in this checkout before offering it the ID.
		const check = `for f in "$1"/.agent/sessions/"$2"/scopes/agent/*/snapshots/snapshot_latest.json; do
  if [ -f "$f" ] && jq -e '.data.messages | type == "array"' "$f" >/dev/null; then exit 0; fi
done
exit 1`
		if _, _, err := runAt(row.Host, "sh", "-c", check, "sh", row.checkout(), row.SessionID); err != nil {
			return fmt.Errorf("no persisted Strands snapshot for %q in %s", row.SessionID, row.checkout())
		}
	}
	return nil
}

func newSessionCommand(host, harness, repo string) (*exec.Cmd, error) {
	entry, err := findSessionHarness(host, harness)
	if err != nil {
		return nil, err
	}
	return nativeSessionCommand(host, repo, entry.Command, entry.Launch.StartArgs)
}

func nativeSessionCommand(host, dir, command string, args []string) (*exec.Cmd, error) {
	if host == "local" {
		cmd := exec.Command(command, args...)
		cmd.Dir = dir
		return cmd, nil
	}
	if !configuredSessionHost(host) {
		return nil, fmt.Errorf("unknown session host %q", host)
	}
	for _, arg := range append([]string{command, dir}, args...) {
		if !utf8.ValidString(arg) || strings.ContainsRune(arg, 0) {
			return nil, errors.New("remote command arguments must be UTF-8 text without NUL")
		}
	}
	// SSH passes commands through the remote login shell. Keep the terminal's
	// stdin available and transport cwd and argv as data across both shells.
	request, err := json.Marshal(map[string]any{"dir": dir, "command": command, "args": append([]string{}, args...)})
	if err != nil {
		return nil, err
	}
	payload := base64.StdEncoding.EncodeToString(request)
	script := `nu --no-config-file -c 'let r = ("PAYLOAD" | decode base64 | decode utf-8 | from json); if $r.dir != "" { cd $r.dir }; exec $r.command ...$r.args'`
	return exec.Command("ssh", "-t", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3", "--", host, strings.Replace(script, "PAYLOAD", payload, 1)), nil
}
