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
	"sync"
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
	remote    bool
	messages  int
	capture   string
	lastReply string
	saved     string
	source    *provider.Manifest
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
	hosts  []centerHost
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

func addCapturedThreads(rows []centerRow, threads []capturedThread, host, home, machine string) []centerRow {
	local := map[[2]string]int{}
	for i, row := range rows {
		if row.Host == machine && row.SessionID != "" && row.source == nil {
			local[centerThreadKey(row.Agent, row.SessionID)] = i
		}
	}
	for _, thread := range threads {
		if host == "" || thread.Host != host || thread.ID == "" || thread.Capture == "" {
			continue
		}
		key := [2]string{thread.Harness, thread.ID}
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

func centerProviderAction(manifest provider.Manifest, operation, id string) (json.RawMessage, error) {
	return invokeCenterProvider(manifest, operation, map[string]string{"session_id": id})
}

func invokeCenterProvider(manifest provider.Manifest, operation string, fields map[string]string) (json.RawMessage, error) {
	input, err := json.Marshal(fields)
	if err != nil {
		return nil, err
	}
	call, err := provider.Invoke(context.Background(), manifest, provider.Request{
		RequestID:  "agent-center",
		Capability: "agent-center." + operation,
		Operation:  operation,
		Input:      input,
	}, provider.InvokeOptions{Timeout: 5 * time.Second})
	if err != nil {
		return nil, err
	}
	if call.Result.Status != provider.ResultOK {
		return nil, fmt.Errorf("%s: %s", manifest.Name, call.Result.Message)
	}
	return call.Result.Output, nil
}

type capturesLoaded struct {
	machine string
	host    string
	threads []capturedThread
	err     error
}

func readCaptures(machine string) capturesLoaded {
	result := capturesLoaded{machine: machine}
	info, _, err := runAt(machine, "atuin", "info")
	if err != nil {
		result.err = err
		return result
	}
	for line := range strings.SplitSeq(string(info), "\n") {
		if id, ok := strings.CutPrefix(line, "host id: "); ok {
			result.host = strings.TrimSpace(id)
			break
		}
	}
	if result.host == "" {
		result.err = fmt.Errorf("missing Atuin host ID")
		return result
	}
	result.threads, result.err = readAtJSON[[]capturedThread](machine, "atuin", "threads", "list", "--style", "json")
	return result
}

func readCenter(origin string, filters filters, machines []string) centerData {
	var result centerData
	var originErr, boardErr, liveErr error
	var live attentionSnapshot
	var group sync.WaitGroup
	group.Go(func() {
		args := []string{"pane", "context"}
		if origin != "" {
			args = append(args, origin)
		}
		result.origin, originErr = readJSON[centerOrigin]("ty", args...)
		if originErr == nil && result.origin.Pane.Cwd == "" && origin != "" {
			if directory, err := os.Getwd(); err == nil {
				cwd := url.URL{Scheme: "file", Path: directory}
				result.origin.Pane.Cwd = cwd.String()
			}
		}
	})
	group.Go(func() { result.board, boardErr = filters.collect() })

	group.Go(func() {
		args := []string{"attention", "--json"}
		args = append(args, machines...)
		live, liveErr = readJSON[attentionSnapshot]("agents", args...)
		if liveErr != nil && len(args) > 2 {
			live, _ = readJSON[attentionSnapshot]("agents", args[:2]...)
			for _, host := range args[2:] {
				live.Hosts = append(live.Hosts, centerHost{Host: host, State: "unavailable"})
			}
		}
	})
	group.Wait()
	for _, failure := range []struct {
		name string
		err  error
	}{{"Origin pane", originErr}, {"Tasks", boardErr}, {"Agent discovery", liveErr}} {
		if failure.err != nil {
			result.errors = append(result.errors, failure.name+": "+failure.err.Error())
		}
	}
	result.errors = append(result.errors, result.board.Errors...)
	result.hosts = live.Hosts

	home, _ := os.UserHomeDir()
	saved := map[[2]string][]workspace{}
	for _, w := range result.board.workspaceRecords {
		if session := w.sessionID(); session != "" {
			key := [2]string{strings.ToLower(w.Agent), session}
			saved[key] = append(saved[key], w)
		}
	}
	active := map[string]bool{}
	for _, row := range live.Agents {
		row.remote = row.Host != "local" && slices.Contains(machines, row.Host)
		row.ID = fmt.Sprintf("%s:%d", row.Host, row.PaneID)
		if row.Address != "" {
			row.ID = row.Address
		}
		if row.PaneTitle != "" {
			parts := strings.Split(row.PaneTitle, " | ")
			if len(parts) >= 4 && strings.EqualFold(parts[len(parts)-2], row.Agent) {
				row.PaneTitle = strings.Join(parts[1:len(parts)-2], " | ")
			}
			if strings.EqualFold(row.PaneTitle, row.Agent) {
				row.PaneTitle = ""
			}
			if row.Title == "" {
				row.Title = row.PaneTitle
			}
		}
		if row.Title == "" {
			row.Title = row.Request
		}
		if row.Title == "" {
			row.Title = row.Repo
		}
		if row.Title == "" {
			row.Title = row.Workspace
		}
		if row.Title == "" {
			row.Title = row.Agent
		}
		row.Area = (task{Repo: row.checkout()}).area(home)
		if row.Host == "local" && paneAddress.MatchString(row.Address) && row.SessionID != "" {
			if matching := saved[[2]string{strings.ToLower(row.Agent), row.SessionID}]; len(matching) == 1 {
				active[matching[0].ID] = true
				row.TaskID = matching[0].Task
				if c := result.findTask(row.TaskID); c != nil {
					row.Area = c.Area
					row.Title = c.Task.Description
				}
			}
		}
		result.rows = append(result.rows, row)
	}
	for _, w := range result.board.workspaceRecords {
		if w.ID == "" || w.sessionID() == "" || active[w.ID] {
			continue
		}
		row := centerRow{
			ID: "saved:" + w.ID, Title: filepath.Base(w.Cwd), TaskID: w.Task,
			Host: "local", Agent: w.Agent, Status: "saved", Repo: w.Cwd,
			Area: (task{Repo: w.Cwd}).area(home), SessionID: w.sessionID(), saved: w.ID,
		}
		if card := result.findTask(w.Task); card != nil {
			row.Title, row.Area = card.Task.Description, card.Area
		}
		result.rows = append(result.rows, row)
	}

	{
		manifests, err := centerProviders()
		if err != nil {
			result.errors = append(result.errors, "Providers: "+err.Error())
		}
		for _, loaded := range manifests {
			manifest := loaded.Manifest
			if _, ok := manifest.Actions["agent-center.discover"]; !ok {
				continue
			}
			body, err := centerProviderAction(manifest, "discover", "")
			var rows []centerRow
			if err == nil {
				err = json.Unmarshal(body, &rows)
			}
			if err != nil {
				result.errors = append(result.errors, manifest.Name+": "+err.Error())
				continue
			}
			ids := map[string]bool{}
			for _, row := range rows {
				if row.ID == "" || row.Title == "" || ids[row.ID] {
					continue
				}
				ids[row.ID] = true
				row.ID = manifest.Name + ":" + row.ID
				row.source = &manifest
				row.Area = (task{Repo: row.Repo}).area(home)
				if c := result.findTask(row.TaskID); c != nil {
					row.Area = c.Area
				}
				result.rows = append(result.rows, row)
			}
		}
	}
	return result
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
