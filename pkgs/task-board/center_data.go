package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	"github.com/roshbhatia/go-utils/provider"
)

type centerRow struct {
	ID         string `json:"id"`
	Title      string `json:"title"`
	Host       string `json:"host"`
	Agent      string `json:"agent"`
	Status     string `json:"status"`
	Reason     string `json:"reason"`
	Repo       string `json:"repo"`
	Worktree   string `json:"worktree"`
	Branch     string `json:"branch"`
	Since      int64  `json:"since"`
	Area       string `json:"area"`
	TaskID     string `json:"task"`
	SessionID  string `json:"session_id"`
	Review     string `json:"review_url"`
	remote     bool
	nativePath string
	capture    string
	source     *provider.Manifest
}

var hostAlias = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9.-]*$`)

func centerConfigHome() string {
	if config := os.Getenv("XDG_CONFIG_HOME"); config != "" {
		return config
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".config")
}

func centerHosts() []string {
	var settings struct {
		Hosts []string `json:"hosts"`
	}
	if configured := os.Getenv("SYSINIT_AGENT_CENTER_HOSTS"); configured != "" {
		settings.Hosts = strings.Fields(configured)
	} else {
		data, err := os.ReadFile(filepath.Join(centerConfigHome(), "sysinit", "agent-center", "hosts.json"))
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

func sameCheckout(repo, directory string) bool {
	if !filepath.IsAbs(repo) || !filepath.IsAbs(directory) {
		return false
	}
	relative, err := filepath.Rel(repo, directory)
	return err == nil && relative != ".." && !strings.HasPrefix(relative, ".."+string(filepath.Separator))
}

func (r centerRow) checkout() string {
	if r.Worktree != "" {
		return r.Worktree
	}
	return r.Repo
}

type capturedThread struct {
	Capture   string    `json:"atuin_id"`
	Host      string    `json:"host"`
	Directory string    `json:"cwd"`
	Updated   time.Time `json:"updated_at"`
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
		row.capture = thread.Capture
		if name, _, _ := strings.Cut(strings.TrimSpace(thread.Preview), "\n"); name != "" && row.TaskID == "" {
			row.Title = name
		}
		if row.Title == "" {
			row.Title = filepath.Base(thread.Directory)
		}
	}
	return rows
}
