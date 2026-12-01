package main

import (
	"encoding/json"
	"strings"
	"testing"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/roshbhatia/go-utils/cell"
	"github.com/roshbhatia/go-utils/provider"
)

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

func TestCenterSessionUsesExactLinksAndSeparatesScopes(t *testing.T) {
	m := newCenter("", "", false)
	m.view = 1
	m.data.origin.Address = "pane"
	m.data.origin.Pane.Workspace = "origin"
	m.data.origin.Pane.Cwd = "file:///checkout/subdir"
	m.data.rows = []centerRow{
		{ID: "live", Host: "local", Workspace: "origin", Area: "personal", TaskID: "linked"},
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

func TestCenterUsesProviderProtocol(t *testing.T) {
	manifest := provider.Manifest{
		Version: provider.Version, Name: "fixture", Description: "Fixture transcript provider",
		Command: []string{"/bin/sh", "-c", `
			IFS= read -r request
			case "$request" in *'"session_id":"exact-thread"'*) ;; *) exit 7 ;; esac
			printf '%s\n' '{"version":"provider/v1","kind":"result","requestId":"agent-center","status":"ok","output":"# Saved transcript"}'
		`},
		Actions: map[string]provider.Action{"agent-center.transcript": {Description: "Read a transcript"}},
	}
	output, err := centerProviderAction(manifest, "transcript", "exact-thread")
	var markdown string
	if err != nil || json.Unmarshal(output, &markdown) != nil || markdown != "# Saved transcript" {
		t.Fatalf("transcript output = %s, err = %v", output, err)
	}
}
