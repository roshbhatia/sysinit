package main

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/roshbhatia/go-utils/paths"
)

type sessionHandoff struct {
	SourceMachine           string          `json:"source_machine,omitempty"`
	SourceCheckout          string          `json:"source_checkout,omitempty"`
	DestinationRevision     string          `json:"destination_revision,omitempty"`
	TargetMachine           string          `json:"target_machine"`
	DestinationCheckout     string          `json:"destination_checkout"`
	ContinueCommand         []string        `json:"continue_command,omitempty"`
	Controller              string          `json:"controller"`
	Source                  string          `json:"source"`
	Target                  string          `json:"target"`
	Harness                 string          `json:"harness"`
	Mode                    string          `json:"mode"`
	Digest                  string          `json:"digest"`
	Evidence                string          `json:"evidence"`
	Checkout                string          `json:"checkout,omitempty"`
	Repository              string          `json:"repository,omitempty"`
	Revision                string          `json:"revision,omitempty"`
	Changes                 []string        `json:"working_tree_files"`
	ChangesUnavailable      string          `json:"working_tree_unavailable,omitempty"`
	TurnFiles               []string        `json:"turn_files,omitempty"`
	TurnUnavailable         string          `json:"turn_unavailable,omitempty"`
	ConversationUnavailable string          `json:"conversation_unavailable,omitempty"`
	Tests                   []reviewTest    `json:"recorded_tests"`
	Messages                []reviewMessage `json:"messages"`
	Next                    string          `json:"next"`
	DestinationID           string          `json:"destination_id,omitempty"`
	ResultRef               string          `json:"result_ref,omitempty"`
	PacketPath              string          `json:"packet_path,omitempty"`
	Completed               string          `json:"completed,omitempty"`
}

func (h sessionHandoff) String() string {
	if h.Completed != "" {
		result := fmt.Sprintf("%s → %s on %s\nBrief: %s", h.Source, h.Harness, h.Target, h.PacketPath)
		if h.SourceMachine != "" {
			result += "\nSource machine: " + clean(h.SourceMachine)
		}
		if h.ResultRef != "" {
			result += "\nImported conversation: " + h.ResultRef
		}
		if len(h.ContinueCommand) > 0 {
			result += "\n" + handoffCommandText(h.ContinueCommand)
		}
		if h.ResultRef == "" {
			result += "\nAt the first prompt, ask the agent to read the brief above."
		}
		return result
	}
	var b strings.Builder
	fmt.Fprintf(&b, "Handoff from %s (controller %s)\nDestination: %s on %s\n", h.Source, clean(h.Controller), h.Harness, h.Target)
	fmt.Fprintf(&b, "Destination machine: %s\nDestination checkout: %s\n", clean(h.TargetMachine), clean(h.DestinationCheckout))
	if h.Repository != "" {
		fmt.Fprintln(&b, "Repository: "+h.Repository)
		fmt.Fprintln(&b, "Source machine: "+clean(h.SourceMachine))
		fmt.Fprintln(&b, "Destination revision: "+clean(h.DestinationRevision))
	}
	if h.Mode == "goose-import" {
		fmt.Fprintln(&b, "Goose will import the visible messages below into a new conversation.")
	} else {
		fmt.Fprintln(&b, "Apply saves a Markdown brief for this harness. Open it when starting the destination conversation.")
	}
	sourceCheckout := h.SourceCheckout
	if sourceCheckout == "" {
		sourceCheckout = h.Checkout
	}
	fmt.Fprintf(&b, "\nEvidence: %s\nSource checkout: %s\nSource revision: %s\n", clean(h.Evidence), clean(sourceCheckout), clean(h.Revision))
	fmt.Fprintln(&b, "\nWorking tree at review time")
	if h.ChangesUnavailable != "" {
		fmt.Fprintln(&b, h.ChangesUnavailable)
	} else if len(h.Changes) == 0 {
		fmt.Fprintln(&b, "No file changes recorded.")
	}
	for _, p := range h.Changes {
		fmt.Fprintln(&b, clean(p))
	}
	fmt.Fprintln(&b, "\nChanges recorded in the source turn")
	if h.TurnUnavailable != "" {
		fmt.Fprintln(&b, h.TurnUnavailable)
	}
	for _, p := range h.TurnFiles {
		fmt.Fprintln(&b, clean(p))
	}
	fmt.Fprintln(&b, "\nTests recorded in the source turn")
	if len(h.Tests) == 0 {
		fmt.Fprintln(&b, "No test result recorded.")
	}
	for _, t := range h.Tests {
		fmt.Fprintf(&b, "%s (exit %d)\n", clean(t.Command), t.ExitCode)
	}
	fmt.Fprintln(&b, "\nRecent visible conversation")
	if h.ConversationUnavailable != "" {
		fmt.Fprintln(&b, h.ConversationUnavailable)
	}
	for _, m := range h.Messages {
		fmt.Fprintf(&b, "\n%s\n%s\n", m.Role, reviewText(m.Text))
	}
	fmt.Fprintf(&b, "\nNext: %s\n", h.Next)
	fmt.Fprintln(&b, "The brief includes up to 24 recent visible messages plus the metadata above. Working files and processes stay on the source machine.")
	if h.Digest != "" {
		fmt.Fprintln(&b, "Preview digest: "+h.Digest)
	}
	return strings.TrimRight(b.String(), "\n")
}

var handoffPlainArg = regexp.MustCompile(`^[a-zA-Z0-9_./:%+=@-]+$`)

func handoffCommandText(argv []string) string {
	words := make([]string, len(argv))
	for i, word := range argv {
		if handoffPlainArg.MatchString(word) {
			words[i] = word
		} else {
			words[i] = "'" + strings.ReplaceAll(word, "'", `'"'"'`) + "'"
		}
	}
	return strings.Join(words, " ")
}

func (h sessionHandoff) continueCommand() []string {
	if h.ResultRef != "" {
		return []string{"agents", "resume", h.ResultRef}
	}
	return []string{"agents", "new", h.Harness, "--host", h.Target, "--repo", h.DestinationCheckout}
}

type handoffProbe struct {
	Operation  string `json:"operation"`
	Harness    string `json:"harness"`
	Checkout   string `json:"checkout"`
	Repository string `json:"repository,omitempty"`
}

type handoffDestinationInfo struct {
	Machine  string `json:"machine"`
	Checkout string `json:"checkout"`
	Engine   string `json:"engine"`
	Revision string `json:"revision,omitempty"`
}

func probeLocalHandoff(p handoffProbe) (handoffDestinationInfo, error) {
	var result handoffDestinationInfo
	var catalog struct{ Agents []sessionHarness }
	b, err := os.ReadFile(filepath.Join(centerConfigHome(), "sysinit", "agents.json"))
	if err != nil {
		return result, err
	}
	if err = json.Unmarshal(b, &catalog); err != nil {
		return result, err
	}
	index := slices.IndexFunc(catalog.Agents, func(a sessionHarness) bool { return a.Name == p.Harness })
	if index < 0 {
		return result, fmt.Errorf("unknown destination harness %q", p.Harness)
	}
	a := catalog.Agents[index]
	if _, err = exec.LookPath(a.Command); err != nil {
		return result, fmt.Errorf("destination harness %s unavailable: %w", p.Harness, err)
	}
	dir := p.Checkout
	if p.Repository != "" {
		if !handoffGitHubOrigin.MatchString("https://github.com/"+p.Repository) || !strings.EqualFold(filepath.ToSlash(dir), "github/personal/"+p.Repository) || strings.Contains(p.Repository, "..") {
			return result, errors.New("invalid destination repository")
		}
		home, err := os.UserHomeDir()
		if err != nil {
			return result, err
		}
		dir = filepath.Join(home, dir)
	}
	if !filepath.IsAbs(dir) {
		return result, errors.New("no destination checkout identified")
	}
	dir, err = filepath.EvalSymlinks(dir)
	if err != nil {
		return result, err
	}
	stat, err := os.Stat(dir)
	if err != nil {
		return result, err
	}
	if !stat.IsDir() {
		return result, fmt.Errorf("destination checkout %s is not a directory", dir)
	}
	if p.Repository != "" {
		out, _, err := runCommand("git", "-C", dir, "remote", "get-url", "origin")
		match := handoffGitHubOrigin.FindStringSubmatch(strings.TrimSuffix(strings.TrimSpace(string(out)), ".git"))
		if err != nil || len(match) != 2 || !strings.EqualFold(match[1], p.Repository) {
			return result, fmt.Errorf("destination checkout %s must have origin %s", dir, p.Repository)
		}
	}
	host, err := os.Hostname()
	if err != nil {
		return result, err
	}
	result = handoffDestinationInfo{Machine: host, Checkout: dir, Engine: a.SessionProvider}
	if p.Repository != "" {
		rev, _, err := runCommand("git", "-C", dir, "rev-parse", "--verify", "HEAD")
		if err != nil {
			branch, _, headErr := runCommand("git", "-C", dir, "symbolic-ref", "--quiet", "HEAD")
			if headErr != nil || !strings.HasPrefix(string(branch), "refs/heads/") {
				return result, errors.New("destination checkout has no readable HEAD revision")
			}
			result.Revision = "unborn " + strings.TrimSpace(string(branch))
		} else {
			result.Revision = strings.TrimSpace(string(rev))
		}
	}
	return result, nil
}

// Only destination metadata crosses SSH during preview.
func handoffDestination(machine string, h sessionHandoff) (handoffDestinationInfo, error) {
	probe := handoffProbe{Operation: "inspect", Harness: h.Harness, Checkout: h.Checkout, Repository: h.Repository}
	if machine == "local" {
		return probeLocalHandoff(probe)
	}
	b, _ := json.Marshal(probe)
	out, _, err := runWithInput(string(b), "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3", "--", machine, "task-board --receive-session-handoff")
	var result handoffDestinationInfo
	if err != nil {
		return result, fmt.Errorf("check receiver on %s: %w", machine, err)
	}
	if err = json.Unmarshal(out, &result); err != nil {
		return result, err
	}
	if result.Machine == "" || !filepath.IsAbs(result.Checkout) {
		return result, errors.New("unexpected destination identity")
	}
	if h.Repository != "" && result.Revision == "" {
		return result, errors.New("update task-board on the destination to verify its checkout revision")
	}
	return result, nil
}

var handoffGitHubOrigin = regexp.MustCompile(`^(?:https://github\.com/|git@github\.com:|ssh://git@github\.com/)([A-Za-z0-9-]+/[A-Za-z0-9_.-]+)$`)

// Resolve linked worktrees through the common Git directory. A display path or
// task tag alone cannot establish that its conversation may leave this machine.
func handoffPersonalRepository(row centerRow) (string, string, error) {
	denied := errors.New("cross-host actions require an identified personal checkout allowed by the source machine's repository policy")
	if row.Area == "work" || row.source != nil || !filepath.IsAbs(row.checkout()) {
		return "", "", denied
	}
	common, _, err := runAt(row.Host, "git", "-C", row.checkout(), "rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir")
	if err != nil {
		return "", "", denied
	}
	checkout, gitDir, found := strings.Cut(strings.TrimSpace(string(common)), "\n")
	if !found || filepath.Base(gitDir) != ".git" {
		return "", "", denied
	}
	homeOut, _, err := runAt(row.Host, "sh", "-c", `cd "$HOME" && pwd -P`)
	if err != nil {
		return "", "", denied
	}
	home := strings.TrimSpace(string(homeOut))
	if !filepath.IsAbs(home) || sameCheckout(filepath.Join(home, "github", "work"), checkout) {
		return "", "", denied
	}
	relative, err := filepath.Rel(filepath.Join(home, "github", "personal"), filepath.Dir(gitDir))
	if err != nil {
		return "", "", denied
	}
	origin, _, err := runAt(row.Host, "git", "-C", row.checkout(), "remote", "get-url", "origin")
	if err != nil {
		return "", "", denied
	}
	match := handoffGitHubOrigin.FindStringSubmatch(strings.TrimSuffix(strings.TrimSpace(string(origin)), ".git"))
	if len(match) != 2 || !strings.EqualFold(filepath.ToSlash(relative), match[1]) {
		return "", "", denied
	}
	var policy struct{ LocalOnlyRepositories []string }
	b, _, err := runAt(row.Host, "sh", "-c", `cat "${XDG_CONFIG_HOME:-$HOME/.config}/sysinit/agents.json"`)
	if err != nil || json.Unmarshal(b, &policy) != nil || policy.LocalOnlyRepositories == nil {
		return "", "", fmt.Errorf("source repository transfer policy unavailable on %s", row.Host)
	}
	for _, pattern := range policy.LocalOnlyRepositories {
		blocked, err := filepath.Match(strings.ToLower(pattern), strings.ToLower(match[1]))
		if err != nil {
			return "", "", fmt.Errorf("invalid local-only repository pattern %q", pattern)
		}
		if blocked {
			return "", "", denied
		}
	}
	return match[1], filepath.Join("github", "personal", relative), nil
}

func handoffSession(row centerRow, target, harness string, apply bool) (sessionHandoff, error) {
	var h sessionHandoff
	if target != "local" && !slices.Contains(centerHosts(), target) {
		return h, fmt.Errorf("unknown destination host %q", target)
	}
	var err error
	controller, _ := os.Hostname()
	ref := sessionRefFor(row)
	if ref == "" {
		return h, errors.New("choose an identified source session")
	}
	if row.Host != "local" || target != "local" {
		if apply {
			return h, errors.New("apply a cross-host handoff with the digest of its reviewed preview (--apply --expect DIGEST)")
		}
		// Check data ownership before reading a transcript or contacting its destination.
		h, err = transferableSource(row)
		if err != nil {
			return h, err
		}
	} else {
		h.Checkout = row.checkout()
		r, e := reviewSession(row)
		if e != nil {
			return h, e
		}
		h.addReview(r)
	}
	h.Controller, h.Source, h.Target, h.Harness, h.Mode = controller, ref, target, harness, "brief"
	destination, err := handoffDestination(target, h)
	if err != nil {
		return h, err
	}
	h.TargetMachine, h.DestinationCheckout = destination.Machine, destination.Checkout
	if row.Host == target && target != "local" && h.SourceMachine != h.TargetMachine {
		return h, errors.New("the source and destination reported different machine identities for the same host")
	}
	h.DestinationRevision = destination.Revision
	if destination.Engine == "goose-cli" && len(h.Messages) > 0 {
		h.Mode = "goose-import"
	}
	if h.Repository != "" && h.Mode == "goose-import" {
		h.Next = "Open the imported conversation in the destination checkout and confirm the remaining work."
	}
	h.Digest = handoffDigest(h)
	if apply {
		return dispatchHandoff(h)
	}
	return h, nil
}

func (h *sessionHandoff) addReview(r sessionReview) {
	h.Next = "Read the latest exchange and confirm the remaining work before continuing."
	h.Evidence = r.Source
	h.Revision = r.Revision
	h.Changes = r.WorkingTree.Files
	h.ChangesUnavailable = r.WorkingTree.Unavailable
	h.TurnFiles = r.Turn.Files
	h.TurnUnavailable = r.Turn.Unavailable
	h.ConversationUnavailable = r.ConversationUnavailable
	h.Tests = r.Tests
	for _, m := range r.Messages {
		if (m.Role == "user" || m.Role == "assistant") && strings.TrimSpace(m.Text) != "" {
			m.Text = reviewText(m.Text)
			h.Messages = append(h.Messages, m)
		}
	}
	if len(h.Messages) == 0 && h.ConversationUnavailable == "" {
		h.ConversationUnavailable = "No user or assistant messages are available for handoff."
	}
	if len(h.Messages) > 0 && h.Messages[len(h.Messages)-1].Role == "user" {
		h.Next = "Continue from the last user request shown above."
	}
}

func handoffDigest(h sessionHandoff) string {
	h.Digest = ""
	data, _ := json.Marshal(h)
	return fmt.Sprintf("%x", sha256.Sum256(data))
}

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

func handoffStateDir() (string, error) {
	state, err := paths.StateHomeE()
	if err != nil {
		return "", err
	}
	return filepath.Join(state, "sysinit", "agents", "handoffs"), nil
}

func readHandoffFile(path string) (sessionHandoff, error) {
	var h sessionHandoff
	b, err := os.ReadFile(path)
	if err == nil {
		err = json.Unmarshal(b, &h)
	}
	return h, err
}

func listHandoffs() ([]sessionHandoff, error) {
	root, err := handoffStateDir()
	if err != nil {
		return nil, err
	}
	paths, err := filepath.Glob(filepath.Join(root, "receipts", "*.json"))
	if err != nil {
		return nil, err
	}
	received, err := filepath.Glob(filepath.Join(root, "packets", "*", "result.json"))
	if err != nil {
		return nil, err
	}
	seen := map[string]bool{}
	var results []sessionHandoff
	for i, p := range append(paths, received...) {
		h, err := readHandoffFile(p)
		if err != nil {
			return nil, err
		}
		if seen[h.Digest] {
			continue
		}
		seen[h.Digest] = true
		if i >= len(paths) {
			// Source references are originally relative to the controller. An
			// inbound receipt must never make its controller's "local" ID refer
			// to a different conversation in the receiver's native store.
			if parts, err := parseSessionRef(h.Source); err == nil && parts[0] == "session" {
				machine := h.SourceMachine
				if machine == "" && parts[1] == "local" {
					machine = h.Controller
				}
				switch {
				case machine != "" && strings.EqualFold(machine, h.TargetMachine), parts[1] == h.Target:
					parts[1] = "local"
				case machine != "":
					parts[1] = machine
					for _, alias := range centerHosts() {
						short, _, _ := strings.Cut(machine, ".")
						if strings.EqualFold(alias, machine) || strings.EqualFold(alias, short) {
							parts[1] = alias
							break
						}
					}
				}
				for i := range parts {
					parts[i] = url.PathEscape(parts[i])
				}
				h.Source = strings.Join(parts, "/")
			}
			h.Target = "local"
			if h.DestinationID != "" {
				h.ResultRef = sessionRefFor(centerRow{Host: "local", Agent: h.Harness, SessionID: h.DestinationID})
			}
			h.ContinueCommand = h.continueCommand()
		}
		results = append(results, h)
	}
	slices.SortFunc(results, func(a, b sessionHandoff) int { return strings.Compare(b.Completed, a.Completed) })
	return results, nil
}

func savedHandoffRows() []centerRow {
	receipts, _ := listHandoffs()
	var rows []centerRow
	for _, h := range receipts {
		if h.DestinationID != "" {
			rows = append(rows, centerRow{Host: h.Target, Agent: h.Harness, SessionID: h.DestinationID, Repo: h.DestinationCheckout, Status: "saved", Title: "Handoff from " + h.Source, remote: h.Target != "local"})
		}
	}
	return rows
}

func writeHandoffReceipt(path string, h sessionHandoff) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".receipt-*")
	if err != nil {
		return err
	}
	defer func() { _ = os.Remove(f.Name()) }()
	err = json.NewEncoder(f).Encode(h)
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}

func (h sessionHandoff) acceptReceipt(result sessionHandoff) (sessionHandoff, error) {
	_, timestampErr := time.Parse(time.RFC3339Nano, result.Completed)
	valid := result.Digest == h.Digest && timestampErr == nil && result.Target == h.Target && result.TargetMachine == h.TargetMachine && result.DestinationCheckout == h.DestinationCheckout && result.Harness == h.Harness && result.Controller == h.Controller && result.Source == h.Source && result.Mode == h.Mode && result.SourceMachine == h.SourceMachine && result.DestinationRevision == h.DestinationRevision
	packet := filepath.Join(h.Digest, "brief.md")
	valid = valid && filepath.IsAbs(result.PacketPath) && strings.HasSuffix(result.PacketPath, string(filepath.Separator)+packet)
	if h.Mode == "goose-import" {
		valid = valid && gooseNativeID.MatchString(result.DestinationID) && result.ResultRef == sessionRefFor(centerRow{Host: h.Target, Agent: h.Harness, SessionID: result.DestinationID})
	} else {
		valid = valid && result.DestinationID == "" && result.ResultRef == ""
	}
	if !valid {
		return h, errors.New("handoff receipt does not match the requested transfer")
	}
	result.ContinueCommand = result.continueCommand()
	return result, nil
}

func dispatchHandoff(h sessionHandoff) (sessionHandoff, error) {
	root, err := handoffStateDir()
	if err != nil {
		return h, err
	}
	dir := filepath.Join(root, "receipts")
	if err = os.MkdirAll(dir, 0700); err != nil {
		return h, err
	}
	receipt := filepath.Join(dir, h.Digest+".json")
	if existing, err := readHandoffFile(receipt); err == nil {
		return h.acceptReceipt(existing)
	} else if !errors.Is(err, os.ErrNotExist) {
		return h, err
	}
	if h.Target == "local" {
		h, err = receiveHandoff(h)
	} else {
		data, _ := json.Marshal(h)
		out, _, e := runWithInput(string(data), "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3", "--", h.Target, "task-board --receive-session-handoff")
		if e != nil {
			return h, fmt.Errorf("receiving handoff on %s (the destination needs an updated task-board): %w", h.Target, e)
		}
		var result sessionHandoff
		if e = json.Unmarshal(out, &result); e != nil {
			return h, e
		}
		h, err = h.acceptReceipt(result)
	}
	if err != nil {
		return h, err
	}
	if err = writeHandoffReceipt(receipt, h); err != nil {
		return h, fmt.Errorf("handoff completed at %s on %s; retry this transfer to recover its receipt: %w", h.PacketPath, h.Target, err)
	}
	return h, nil
}

const maxHandoffSize = 4 << 20

func receiveSessionHandoffCLI() error {
	var h sessionHandoff
	b, err := io.ReadAll(io.LimitReader(os.Stdin, maxHandoffSize+1))
	if err != nil {
		return err
	}
	if len(b) > maxHandoffSize {
		return errors.New("handoff exceeds the 4 MiB limit")
	}
	var probe handoffProbe
	if err = json.Unmarshal(b, &probe); err != nil {
		return err
	}
	if probe.Operation == "preview-source" {
		var p handoffSourceRequest
		if err := json.Unmarshal(b, &p); err != nil {
			return err
		}
		h, err := reviewTransferableSource(p)
		if err != nil {
			return err
		}
		return json.NewEncoder(os.Stdout).Encode(h)
	}
	if probe.Operation == "inspect" {
		result, err := probeLocalHandoff(probe)
		if err != nil {
			return err
		}
		return json.NewEncoder(os.Stdout).Encode(result)
	}
	if err = json.Unmarshal(b, &h); err != nil {
		return err
	}
	h, err = receiveHandoff(h)
	if err != nil {
		return err
	}
	return json.NewEncoder(os.Stdout).Encode(h)
}

func receiveHandoff(h sessionHandoff) (sessionHandoff, error) {
	if len(h.ContinueCommand) != 0 || h.Digest != handoffDigest(h) || h.Completed != "" || h.PacketPath != "" || h.ResultRef != "" || h.DestinationID != "" {
		return h, errors.New("invalid handoff digest or unexpected result fields")
	}
	localHost, err := os.Hostname()
	if err != nil || localHost != h.TargetMachine {
		return h, errors.New("receiving machine differs from the handoff preview")
	}
	parts, err := parseSessionRef(h.Source)
	if err != nil {
		return h, err
	}
	sourceHost := parts[1]
	if parts[0] == "provider" {
		sourceHost = parts[2]
	}
	if !hostAlias.MatchString(h.Target) || h.Controller == "" || ((sourceHost != "local" || h.Target != "local" || h.Controller != localHost) && (h.Repository == "" || h.SourceMachine == "" || h.DestinationRevision == "")) {
		return h, errors.New("invalid source or destination for handoff")
	}
	root, err := handoffStateDir()
	if err != nil {
		return h, err
	}
	packet := filepath.Join(root, "packets", h.Digest)
	if err = os.MkdirAll(packet, 0700); err != nil {
		return h, err
	}
	record := filepath.Join(packet, "result.json")
	if existing, err := readHandoffFile(record); err == nil {
		return h.acceptReceipt(existing)
	} else if !errors.Is(err, os.ErrNotExist) {
		return h, err
	}
	destination, err := handoffDestination("local", h)
	if err != nil {
		return h, err
	}
	wd := destination.Checkout
	if wd != h.DestinationCheckout || h.DestinationRevision != destination.Revision {
		return h, errors.New("destination checkout or its revision has changed since preview")
	}
	if h.Mode != "brief" && (h.Mode != "goose-import" || destination.Engine != "goose-cli" || len(h.Messages) == 0) {
		return h, errors.New("unsupported handoff format")
	}
	path := filepath.Join(packet, "brief.md")
	if err = os.WriteFile(path, []byte(h.String()+"\n"), 0600); err != nil {
		return h, err
	}
	if h.Mode == "goose-import" {
		h.DestinationID, err = importHandoffGoose(packet, wd, h.Source, h.Messages)
		if err != nil {
			return h, err
		}
		h.ResultRef = sessionRefFor(centerRow{Host: h.Target, Agent: h.Harness, SessionID: h.DestinationID})
	}
	h.ContinueCommand = h.continueCommand()
	h.PacketPath = path
	h.Completed = time.Now().UTC().Format(time.RFC3339Nano)
	// The private Markdown packet holds the conversation. The index needs only lineage.
	h.Messages = nil
	h.Changes = nil
	h.TurnFiles = nil
	h.Tests = nil
	if err = writeHandoffReceipt(record, h); err != nil {
		return h, fmt.Errorf("handoff saved at %s; retry this transfer to recover its receipt: %w", path, err)
	}
	return h, nil
}
