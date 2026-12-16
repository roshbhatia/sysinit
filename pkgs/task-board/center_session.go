package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/x/ansi"
	"github.com/roshbhatia/go-utils/cell"
)

type centerSessionScreen struct {
	operation, step, host, harness, repo string
	row                                  centerRow
	options                              []string
	cursor                               int
	body                                 string
	preview                              sessionHandoff
	sections                             []sessionReviewSection
	tab                                  int
	revision                             string
}

func (screen centerSessionScreen) active() bool { return screen.operation != "" }

// A command may finish after Esc, or after a second request for the same session.
type centerScreenLoaded struct {
	id       uint64
	body     string
	options  []string
	preview  sessionHandoff
	sections []sessionReviewSection
	revision string
	terminal *exec.Cmd
	err      error
}

type centerCommand struct {
	cmd *exec.Cmd
	err error
}

func sessionTerminalAction(row centerRow, resume bool) tea.Cmd {
	return func() tea.Msg {
		cmd, err := attachSessionCommand(row, resume)
		return centerCommand{cmd, err}
	}
}

func (m center) openSessionScreen(operation string) (tea.Model, tea.Cmd) {
	m.screenID++
	m.message = ""
	m.screen = centerSessionScreen{operation: operation, step: "host"}
	if row := m.selected(); row != nil {
		m.screen.row = *row
	}
	if operation == "review" {
		m.screen.step, m.screen.body = "reading", "Reading session…"
		m.updateInspector()
		return m, func() tea.Msg {
			report, err := reviewSession(m.screen.row)
			return centerScreenLoaded{id: m.screenID, sections: report.sections(), revision: report.Revision, err: err}
		}
	}
	m.screen.options = append([]string{"local"}, m.machines...)
	m.updateInspector()
	return m, nil
}

func (m center) acceptScreen(msg centerScreenLoaded) (tea.Model, tea.Cmd) {
	if !m.screen.active() || msg.id != m.screenID {
		return m, nil
	}
	switch {
	case msg.err != nil:
		m.screen.step, m.screen.body = "error", msg.err.Error()
	case msg.terminal != nil:
		m.screen = centerSessionScreen{}
		m.updateInspector()
		return m, tea.ExecProcess(msg.terminal, centerProcessResult)
	case m.screen.step == "loading harnesses":
		m.screen.step, m.screen.options, m.screen.cursor = "harness", msg.options, 0
		if len(msg.options) == 0 {
			m.screen.step, m.screen.body = "error", "No installed harnesses on "+m.screen.host
		}
	case m.screen.step == "reading" && len(msg.sections) > 0:
		m.screen.step, m.screen.sections, m.screen.revision = "review", msg.sections, msg.revision
	case m.screen.step == "preparing":
		m.screen.step, m.screen.body, m.screen.preview = "preview", msg.body, msg.preview
	default:
		m.screen.step, m.screen.body = "finished", msg.body
	}
	m.updateInspector()
	return m, nil
}

func (m center) screenKey(key tea.KeyMsg) (tea.Model, tea.Cmd) {
	name := key.String()
	if m.screen.step == "review" {
		next := m.screen.tab
		switch name {
		case "h", "left", "[":
			next = (next + len(m.screen.sections) - 1) % len(m.screen.sections)
		case "l", "right", "]", "tab":
			next = (next + 1) % len(m.screen.sections)
		case "1", "2", "3", "4":
			next = min(int(name[0]-'1'), len(m.screen.sections)-1)
		}
		if next != m.screen.tab {
			m.screen.tab = next
			m.updateInspector()
			return m, nil
		}
	}
	if name == "esc" || name == "h" && m.screen.step != "review" || name == "q" {
		if m.screen.step == "applying" {
			return m, nil
		}
		if name != "q" && m.screen.step == "harness" {
			return m.openSessionScreen(m.screen.operation)
		}
		m.screen = centerSessionScreen{}
		m.updateInspector()
		return m, nil
	}

	screen := &m.screen
	switch screen.step {
	case "host", "harness":
		switch name {
		case "k", "up":
			screen.cursor = max(0, screen.cursor-1)
		case "j", "down":
			screen.cursor = min(len(screen.options)-1, screen.cursor+1)
		case "enter", "l":
			choice := screen.options[screen.cursor]
			if screen.step == "host" {
				screen.host, screen.step, screen.body = choice, "loading harnesses", "Reading installed harnesses on "+choice+"…"
				screen.repo = ""
				if screen.row.Host == choice && filepath.IsAbs(screen.row.checkout()) {
					screen.repo = screen.row.checkout()
				} else if choice == "local" {
					screen.repo = m.data.origin.directory()
					if screen.repo == "" {
						screen.repo, _ = os.Getwd()
					}
				}
				m.updateInspector()
				return m, func() tea.Msg {
					harnesses, err := sessionHarnesses(choice)
					var names []string
					for _, harness := range harnesses {
						if harness.Available {
							names = append(names, harness.Name)
						}
					}
					return centerScreenLoaded{id: m.screenID, options: names, err: err}
				}
			}
			if name == "l" && screen.operation == "new" {
				return m, nil
			}
			screen.harness, screen.step = choice, "preparing"
			screen.body = "Preparing handoff…"
			if screen.operation == "new" {
				screen.body = "Opening " + choice + "…"
			}
			m.updateInspector()
			return m, func() tea.Msg {
				if screen.operation == "new" {
					cmd, err := newSessionCommand(screen.host, screen.harness, screen.repo)
					return centerScreenLoaded{id: m.screenID, terminal: cmd, err: err}
				}
				preview, err := handoffSession(screen.row, screen.host, screen.harness, false)
				return centerScreenLoaded{id: m.screenID, body: preview.String(), preview: preview, err: err}
			}
		}
		m.updateInspector()
		return m, nil
	case "preview":
		if name == "y" {
			screen.step, screen.body = "applying", "Applying handoff…"
			m.updateInspector()
			return m, func() tea.Msg {
				result, err := applyHandoffPreview(screen.row, screen.preview)
				return centerScreenLoaded{id: m.screenID, body: result.String(), err: err}
			}
		}
	}
	var cmd tea.Cmd
	m.inspector, cmd = m.inspector.Update(key)
	return m, cmd
}

func (m *center) updateSessionInspector() {
	screen := m.screen
	width := max(1, m.width)
	m.inspector.Width, m.inspector.Height = width, max(1, m.height-4)
	var lines []string
	if screen.step == "host" || screen.step == "harness" {
		for i, option := range screen.options {
			line := "  " + clean(option)
			if i == screen.cursor {
				line = accent.Render("› " + clean(option))
			}
			lines = append(lines, cell.Truncate(line, width))
		}
	} else {
		body := screen.body
		if len(screen.sections) > 0 {
			body = screen.sections[screen.tab].Body
		}
		for _, line := range strings.Split(body, "\n") {
			line = ansi.Wrap(clean(line), width, "")
			if len(screen.sections) > 0 {
				switch screen.tab {
				case 0:
					if line == "user" || line == "assistant" {
						line = title.Render(line)
					}
				case 1, 2:
					switch {
					case strings.HasPrefix(line, "diff --git "), strings.HasPrefix(line, "+++ "), strings.HasPrefix(line, "--- "):
						line = title.Render(line)
					case strings.HasPrefix(line, "@@"):
						line = muted.Render(line)
					case strings.HasPrefix(line, "+"):
						line = accent.Render(line)
					case strings.HasPrefix(line, "-"):
						line = warning.Render(line)
					}
				}
			}
			lines = append(lines, line)
		}
	}
	m.inspector.SetContent(strings.Join(lines, "\n"))
	m.inspector.GotoTop()
	if screen.step == "host" || screen.step == "harness" {
		m.inspector.SetYOffset(max(0, screen.cursor-m.inspector.Height+1))
	}
}

func (m center) sessionScreenView() string {
	screen := m.screen
	heading := map[string]string{"review": "Session review", "new": "New session", "handoff": "Session handoff"}[screen.operation]
	location := centerLocation(screen.row)
	if screen.row.SessionID != "" {
		location += " · " + screen.row.SessionID
	}
	if screen.operation == "new" {
		location = "Start a new conversation"
	}
	if screen.host != "" {
		location = screen.host
		if screen.operation == "new" && screen.repo != "" {
			location += " · " + screen.repo
		}
		if screen.harness != "" {
			location += " · " + screen.harness
		}
	}
	tabs := ""
	hint := "j/k Scroll    Esc back"
	if len(screen.sections) > 0 {
		heading = screen.row.Title
		location = strings.Join([]string{screen.row.Host, screen.row.Agent, screen.row.SessionID}, " · ")
		if screen.tab == 2 && screen.row.checkout() != "" {
			location = screen.row.checkout()
			if screen.revision != "" {
				location += " · " + screen.revision
			}
		}
		var labels []string
		for i, section := range screen.sections {
			label := fmt.Sprintf("%d %s", i+1, section.Title)
			if i == screen.tab {
				label = accent.Underline(true).Render(label)
			} else {
				label = muted.Render(label)
			}
			labels = append(labels, label)
		}
		tabs = strings.Join(labels, "   ")
		if cell.Width(tabs) > m.width {
			tabs = cell.Truncate(fmt.Sprintf("%d/%d  %s", screen.tab+1, len(labels), screen.sections[screen.tab].Title), m.width)
		}
		hint = "h/l Section    j/k Scroll    Esc back"
	}
	switch screen.step {
	case "host":
		heading += " · Choose a host"
		hint = "j/k Select    Enter choose host    Esc back"
	case "harness":
		heading += " · Choose a harness"
		hint = "j/k Select    Enter preview handoff    Esc hosts"
		if screen.operation == "new" {
			hint = "j/k Select    Enter start session    Esc hosts"
		}
	case "preview":
		hint = "y Apply handoff    j/k Scroll    Esc discard"
	case "applying":
		hint = "Applying handoff…"
	}
	return fmt.Sprintf("%s\n%s\n%s\n%s\n%s", title.Render(cell.Truncate(clean(heading), m.width)), muted.Render(cell.Truncate(clean(location), m.width)), tabs, m.inspector.View(), cell.Truncate(hint, m.width))
}
