package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/roshbhatia/go-utils/provider"
)

type centerOrigin struct {
	Address string `json:"address"`
	Pane    struct {
		Workspace string `json:"workspace"`
		Cwd       string `json:"cwd"`
	} `json:"pane"`
}

type centerRow struct {
	ID           string `json:"id"`
	Title        string `json:"title"`
	Host         string `json:"host"`
	Workspace    string `json:"workspace"`
	PaneTitle    string `json:"pane_title"`
	MuxWorkspace string `json:"pane_workspace"`
	Agent        string `json:"agent"`
	Status       string `json:"status"`
	Reason       string `json:"reason"`
	Repo         string `json:"repo"`
	Worktree     string `json:"worktree"`
	Branch       string `json:"branch"`
	Since        int64  `json:"since"`
	Request      string `json:"request"`
	Address      string `json:"address"`
	PaneID       int    `json:"pane_id"`
	Area         string `json:"area"`
	TaskID       string `json:"task"`
	SessionID    string `json:"session_id"`
	Review       string `json:"review_url"`
	Plan         string `json:"plan"`
	Terminal     struct {
		Attach string `json:"attach"`
		Browse string `json:"browse"`
		Resume string `json:"resume"`
	} `json:"terminal"`
	remote     bool
	messages   int
	nativePath string
	capture    string
	lastReply  string
	saved      string
	source     *provider.Manifest
}

type centerHost struct {
	Host  string `json:"host"`
	State string `json:"state"`
}

type attentionSnapshot struct {
	Hosts  []centerHost `json:"hosts"`
	Agents []centerRow  `json:"agents"`
}

type centerData struct {
	origin centerOrigin
	rows   []centerRow
	board  board
	errors []string
}

var hostAlias = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9.-]*$`)

func centerConfigHome() string {
	if config := os.Getenv("XDG_CONFIG_HOME"); config != "" {
		return config
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".config")
}

func centerProviders() ([]provider.LoadedManifest, error) {
	directory := os.Getenv("SYSINIT_AGENT_CENTER_PROVIDERS")
	if directory == "" {
		directory = filepath.Join(centerConfigHome(), "sysinit", "agent-center", "providers")
	}
	return provider.Discover(directory)
}

func centerHosts() []string {
	var settings struct {
		Hosts []string `json:"persistentRemoteHosts"`
	}
	if configured := os.Getenv("SYSINIT_AGENT_CENTER_HOSTS"); configured != "" {
		settings.Hosts = strings.Fields(configured)
	} else {
		data, err := os.ReadFile(filepath.Join(centerConfigHome(), "wezterm", "config.json"))
		if err == nil {
			_ = json.Unmarshal(data, &settings)
		}
	}
	local, _ := os.Hostname()
	local, _, _ = strings.Cut(strings.ToLower(local), ".")
	var hosts []string
	for _, candidate := range settings.Hosts {
		host := strings.TrimSuffix(candidate, ".local")
		if host != "local" && hostAlias.MatchString(host) && !strings.EqualFold(host, local) && !slices.Contains(hosts, host) {
			hosts = append(hosts, host)
		}
	}
	return hosts
}

var paneAddress = regexp.MustCompile(`^pane:[a-f0-9]{64}:[0-9]+$`)

func (o centerOrigin) directory() string {
	target, err := url.Parse(o.Pane.Cwd)
	if err == nil && target.Scheme == "file" {
		return target.Path
	}
	return ""
}

func sameCheckout(repo, directory string) bool {
	if !filepath.IsAbs(repo) || !filepath.IsAbs(directory) {
		return false
	}
	relative, err := filepath.Rel(repo, directory)
	return err == nil && relative != ".." && !strings.HasPrefix(relative, ".."+string(filepath.Separator))
}

func (r centerRow) inSession(origin centerOrigin) bool {
	workspace := r.MuxWorkspace
	if workspace == "" {
		workspace = r.Workspace
	}
	return origin.Address != "" && r.Host == "local" && workspace != "" && workspace == origin.Pane.Workspace
}

func (r centerRow) checkout() string {
	if r.Worktree != "" {
		return r.Worktree
	}
	return r.Repo
}

type capturedThread struct {
	Messages  int       `json:"message_count"`
	Capture   string    `json:"atuin_id"`
	Host      string    `json:"host"`
	Directory string    `json:"cwd"`
	Updated   time.Time `json:"updated_at"`
	LastReply string    `json:"last_reply"`
	Harness   string    `json:"harness"`
	ID        string    `json:"session_id"`
	Preview   string    `json:"preview"`
}

func capturedHarness(agent string) string {
	if agent == "claude" {
		return "claude-code"
	}
	return agent
}

func centerThreadKey(agent, id string) [2]string {
	return [2]string{capturedHarness(agent), id}
}

func capturedStoreKey(harness, id, dir string) [3]string {
	scope := ""
	if checkoutScopedHarness(harness) && filepath.IsAbs(dir) {
		scope = filepath.Clean(dir)
	}
	return [3]string{capturedHarness(harness), id, scope}
}

func addCapturedThreads(rows []centerRow, threads []capturedThread, host, home, machine string) []centerRow {
	local := map[[3]string]int{}
	seen := map[[3]string]bool{}
	for i, row := range rows {
		if row.Host == machine && row.SessionID != "" && row.source == nil {
			local[capturedStoreKey(row.Agent, row.SessionID, row.checkout())] = i
		}
	}
	for _, thread := range threads {
		if host == "" || thread.Host != host || thread.ID == "" || thread.Capture == "" {
			continue
		}
		key := capturedStoreKey(thread.Harness, thread.ID, thread.Directory)
		if seen[key] {
			continue
		}
		seen[key] = true
		i, found := local[key]
		if !found {
			agent := thread.Harness
			if agent == "claude-code" {
				agent = "claude"
			}
			i = len(rows)
			area := "unclassified"
			if machine == "local" {
				area = (task{Repo: thread.Directory}).area(home)
			}
			rows = append(rows, centerRow{
				ID: "capture:" + machine + ":" + thread.Capture, Host: machine, remote: machine != "local",
				Agent: agent, Status: "saved", SessionID: thread.ID, Repo: thread.Directory,
				Area: area, Since: thread.Updated.Unix(),
			})
			local[key] = i
		}
		row := &rows[i]
		row.capture, row.lastReply, row.messages = thread.Capture, thread.LastReply, thread.Messages
		if name, _, _ := strings.Cut(strings.TrimSpace(thread.Preview), "\n"); name != "" && row.TaskID == "" && row.PaneTitle == "" {
			row.Title = name
		}
		if row.Title == "" {
			row.Title = filepath.Base(thread.Directory)
		}
	}
	return rows
}

func invokeSessionProvider(row centerRow, operation string, fields map[string]string) (json.RawMessage, error) {
	if fields == nil {
		fields = make(map[string]string)
	}
	fields["session_id"], fields["host"], fields["harness"] = row.SessionID, row.Host, row.Agent
	return invokeCenterProvider(*row.source, operation, fields)
}

func invokeCenterProvider(manifest provider.Manifest, operation string, fields map[string]string) (json.RawMessage, error) {
	result, err := centerProviderResult(manifest, operation, fields)
	return result.Output, err
}

func centerProviderResult(manifest provider.Manifest, operation string, fields map[string]string) (provider.Result, error) {
	input, err := json.Marshal(fields)
	if err != nil {
		return provider.Result{}, err
	}
	call, err := provider.Invoke(context.Background(), manifest, provider.Request{
		RequestID:  "agent-center",
		Capability: "agent-center." + operation,
		Operation:  operation,
		Input:      input,
	}, provider.InvokeOptions{})
	if err != nil {
		return provider.Result{}, err
	}
	if call.Result.Status != provider.ResultOK {
		return provider.Result{}, fmt.Errorf("%s: %s", manifest.Name, call.Result.Message)
	}
	return call.Result, nil
}

func readCenterOrigin(origin string) (centerOrigin, error) {
	args := []string{"pane", "context"}
	if origin != "" {
		args = append(args, origin)
	}
	result, err := readJSON[centerOrigin]("ty", args...)
	if err == nil && result.Pane.Cwd == "" && origin != "" {
		if directory, cwdErr := os.Getwd(); cwdErr == nil {
			cwd := url.URL{Scheme: "file", Path: directory}
			result.Pane.Cwd = cwd.String()
		}
	}
	return result, err
}

func (w workspace) sessionID() string {
	if w.Codex != nil && w.Codex.ThreadID != "" {
		return w.Codex.ThreadID
	}
	return w.Conversation
}

func (d centerData) findTask(id string) *card {
	if id == "" {
		return nil
	}
	for _, lane := range d.board.Lanes {
		for _, c := range lane.Cards {
			if c.Task.UUID == id {
				return &c
			}
		}
	}
	return nil
}
