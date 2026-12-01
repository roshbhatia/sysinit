package main

import (
	"cmp"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/charmbracelet/bubbles/textinput"
	"github.com/charmbracelet/bubbles/viewport"
	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
	"github.com/charmbracelet/x/ansi"
	"github.com/roshbhatia/go-utils/cell"
)

type center struct {
	origin        string
	title         string
	fullscreen    bool
	data          centerData
	captures      capturesLoaded
	board         model
	view, scope   int
	width, height int
	selection     int
	search        textinput.Model
	searching     bool
	detail        bool
	preview       bool
	loading       bool
	message       string
	inspector     viewport.Model
	conversation  conversation
	transcriptErr string
	generation    uint64
	draft         textinput.Model
	recipient     *centerRow
	sending       bool
}

type centerLoaded centerData
type centerMessage struct{ text string }

var centerScopes = []string{"all", "work", "personal", "unclassified"}

func newCenter(origin, title string, fullscreen bool) center {
	search := textinput.New()
	search.Prompt = "/ "
	boardSearch := textinput.New()
	boardSearch.Prompt = "/ "
	return center{
		origin: origin, title: title, fullscreen: fullscreen, width: 80, height: 24,
		loading: true, preview: true, draft: textinput.New(), search: search, inspector: viewport.New(32, 6),
		board: model{
			filters: filters{All: true, Context: "none", Workspaces: true},
			input:   boardSearch, notes: viewport.New(80, 20), busy: true,
		},
	}
}

func (m center) reload() tea.Cmd {
	return tea.Batch(readCaptures, func() tea.Msg { return centerLoaded(readCenter(m.origin, m.board.filters)) })
}

func (m center) Init() tea.Cmd {
	if m.title != "" {
		return tea.Batch(tea.SetWindowTitle(m.title), m.reload())
	}
	return m.reload()
}

func (m center) selected() *centerRow {
	rows := m.rows()
	if len(rows) == 0 {
		return nil
	}
	return &rows[min(m.selection, len(rows)-1)]
}

func (m center) rows() []centerRow {
	query := strings.ToLower(strings.TrimSpace(m.search.Value()))
	area := centerScopes[m.scope]
	directory := m.data.origin.directory()
	matchingTasks := map[string]bool{}
	if m.view == 1 {
		for _, row := range m.data.rows {
			if row.inSession(m.data.origin) && row.TaskID != "" {
				matchingTasks[row.TaskID] = true
			}
		}
	}
	var rows []centerRow
	for _, row := range m.data.rows {
		switch m.view {
		case 0:
			if row.Status != "waiting" && row.Status != "done" && row.Status != "working" && row.Status != "saved" {
				continue
			}
		case 1:
			if !row.inSession(m.data.origin) && !matchingTasks[row.TaskID] && !sameCheckout(row.checkout(), directory) {
				if c := m.data.findTask(row.TaskID); c == nil || !sameCheckout(c.Task.Repo, directory) {
					continue
				}
			}
		}
		rows = append(rows, row)
	}

	for _, lane := range m.data.board.Lanes {
		for _, card := range lane.Cards {
			status := lane.Name
			if m.view == 0 {
				if card.Attempt == nil || attemptStatus(card.Attempt) != "Running" {
					continue
				}
				status = "working"
			}
			if m.view == 1 && !matchingTasks[card.Task.UUID] && !sameCheckout(card.Task.Repo, directory) &&
				(card.Attempt == nil || !sameCheckout(card.Attempt.Cwd, directory)) {
				continue
			}
			rows = append(rows, centerRow{
				ID: card.Task.UUID, Title: card.Task.Description, Host: "local", TaskID: card.Task.UUID,
				Status: status, Area: card.Area, Repo: card.Task.Repo,
			})
		}
	}

	rows = slices.DeleteFunc(rows, func(row centerRow) bool {
		if area != "all" && area != row.Area {
			return true
		}
		value := strings.Join([]string{row.Title, row.Request, row.Host, row.Workspace, row.Agent, row.Status, row.Repo, row.Branch, row.Reason}, " ")
		return !strings.Contains(strings.ToLower(value), query)
	})
	slices.SortStableFunc(rows, func(a, b centerRow) int {
		if rank := centerRank(a.Status) - centerRank(b.Status); rank != 0 {
			return rank
		}
		return cmp.Compare(b.Since, a.Since)
	})
	return rows
}

func centerRank(status string) int {
	switch status {
	case "waiting":
		return 0
	case "working":
		return 1
	case "Review":
		return 2
	case "done":
		return 3
	case "saved":
		return 3
	default:
		return 5
	}
}

func centerStatus(status string) string {
	switch status {
	case "waiting":
		return "Needs input"
	case "done":
		return "Turn finished"
	case "working":
		return "Running"
	case "saved":
		return "Saved session"
	case "Review":
		return "PR review"
	default:
		return status
	}
}

func (m center) filteredBoard() board {
	data := m.data.board
	data.Lanes = slices.Clone(data.Lanes)
	if area := centerScopes[m.scope]; area != "all" {
		for i := range data.Lanes {
			data.Lanes[i].Cards = slices.DeleteFunc(slices.Clone(data.Lanes[i].Cards), func(c card) bool { return c.Area != area })
		}
	}
	return data
}

func (m *center) setBoard(data board) {
	m.data.board = data
	m.board.board = m.filteredBoard()
	m.board.cursors = make([]int, len(data.Lanes))
	m.board.column = min(m.board.column, max(0, len(data.Lanes)-1))
	m.board.busy = false
}

func (m *center) switchView(view int) {
	m.view, m.selection, m.detail = view, 0, false
	m.search.Reset()
	m.updateInspector()
}

type conversationPoll uint64
type conversationLoaded struct {
	generation uint64
	data       conversation
	err        error
}

func (m center) conversationTarget() string {
	if m.view == 2 || (!m.detail && !m.preview) {
		return ""
	}
	if r := m.selected(); r != nil && r.canRead() {
		return r.ID + "|" + r.SessionID
	}
	return ""
}

func (m center) Update(message tea.Msg) (tea.Model, tea.Cmd) {
	before := m.conversationTarget()
	next, cmd := m.update(message)
	n := next.(center)
	after := n.conversationTarget()
	_, reloaded := message.(centerLoaded)
	if before != after || reloaded {
		n.generation++
		n.conversation = conversation{}
		n.transcriptErr = ""
		n.updateInspector()
		if after != "" {
			return n, tea.Batch(cmd, tea.Tick(120*time.Millisecond, func(time.Time) tea.Msg { return conversationPoll(n.generation) }))
		}
	}
	return n, cmd
}

func (m center) update(message tea.Msg) (tea.Model, tea.Cmd) {
	switch msg := message.(type) {
	case conversationPoll:
		if uint64(msg) != m.generation || m.conversationTarget() == "" {
			return m, nil
		}
		row := *m.selected()
		return m, func() tea.Msg {
			data, err := readConversation(row, m.conversation)
			return conversationLoaded{m.generation, data, err}
		}
	case conversationLoaded:
		if msg.generation != m.generation {
			return m, nil
		}
		offset := m.inspector.YOffset
		m.conversation = msg.data
		m.transcriptErr = ""
		if msg.err != nil {
			m.transcriptErr = msg.err.Error()
		}
		m.updateInspector()
		m.inspector.SetYOffset(offset)
		return m, tea.Tick(5*time.Second, func(time.Time) tea.Msg { return conversationPoll(msg.generation) })
	case replyResult:
		m.sending = false
		if msg.err != nil {
			m.message = msg.err.Error()
			return m, nil
		}
		m.message = "Reply queued for " + m.recipient.Agent + " · " + m.recipient.SessionID
		m.recipient = nil
		m.draft.Reset()
		return m, nil
	case centerLoaded, capturesLoaded:
		selected := m.selected()
		switch snapshot := msg.(type) {
		case centerLoaded:
			m.data = centerData(snapshot)
			m.loading = false
			m.setBoard(m.data.board)
		case capturesLoaded:
			m.captures = snapshot
			m.data.rows = slices.DeleteFunc(m.data.rows, func(r centerRow) bool { return r.capture != "" && r.ID == "capture:"+r.capture })
		}
		home, _ := os.UserHomeDir()
		m.data.rows = addCapturedThreads(m.data.rows, m.captures.threads, m.captures.host, home)
		m.selection = 0
		if selected != nil {
			found := false
			for i, row := range m.rows() {
				if row.ID == selected.ID || (row.capture != "" && row.capture == selected.capture) {
					m.selection = i
					found = true
					break
				}
			}
			m.detail = m.detail && found
		}
		m.updateInspector()
		return m, nil
	case centerMessage:
		m.message = msg.text
		if m.title != "" {
			return m, tea.SetWindowTitle(m.title)
		}
		return m, nil
	case centerDocument:
		file, err := os.CreateTemp("", "agent-center-*.md")
		if err != nil {
			m.message = err.Error()
			return m, nil
		}
		path := file.Name()
		_, writeErr := file.WriteString(string(msg))
		closeErr := file.Close()
		if writeErr != nil || closeErr != nil {
			_ = os.Remove(path)
			m.message = fmt.Sprintf("Write handoff: %v", errors.Join(writeErr, closeErr))
			return m, nil
		}
		return m, tea.ExecProcess(exec.Command("leaf", "open", path), func(err error) tea.Msg {
			_ = os.Remove(path)
			return centerProcessResult(err)
		})
	case loaded:
		if msg.err == nil {
			m.setBoard(msg.board)
			if m.board.detail {
				m.board.updateDetails()
			}
			return m, nil
		}
	case tea.WindowSizeMsg:
		m.width, m.height = msg.Width, msg.Height
		m.draft.Width = max(1, m.width-3)
		boardSize := tea.WindowSizeMsg{Width: msg.Width, Height: max(0, msg.Height-2)}
		next, cmd := m.board.Update(boardSize)
		m.board = next.(model)
		m.search.Width = max(1, min(50, m.width-4))
		m.updateInspector()
		return m, cmd
	case tea.KeyMsg:
		if msg.String() == "ctrl+c" {
			return m, tea.Quit
		}
		if m.recipient != nil {
			if m.sending {
				return m, nil
			}
			switch msg.String() {
			case "esc":
				m.recipient = nil
				m.draft.Reset()
				m.message = ""
				return m, nil
			case "enter":
				if strings.TrimSpace(m.draft.Value()) != "" {
					m.sending = true
					m.message = "Queueing reply…"
					return m, sendReply(*m.recipient, m.draft.Value())
				}
				return m, nil
			}
			var cmd tea.Cmd
			m.draft, cmd = m.draft.Update(msg)
			return m, cmd
		}
		if m.searching {
			if msg.String() == "enter" || msg.String() == "esc" {
				m.searching = false
				m.search.Blur()
				return m, nil
			}
			var cmd tea.Cmd
			m.search, cmd = m.search.Update(msg)
			m.selection = 0
			m.updateInspector()
			return m, cmd
		}
		if m.view != 2 || (!m.board.filtering && !m.board.annotating && !m.board.confirm) {
			switch msg.String() {
			case "q":
				return m, tea.Quit
			case "1", "2", "3":
				m.switchView(int(msg.String()[0] - '1'))
				return m, nil
			case "[":
				m.switchView((m.view + 2) % 3)
				return m, nil
			case "]":
				m.switchView((m.view + 1) % 3)
				return m, nil
			case "tab":
				m.scope, m.selection, m.detail = (m.scope+1)%len(centerScopes), 0, false
				m.board.detail = false
				m.setBoard(m.data.board)
				m.updateInspector()
				return m, nil
			case "r":
				if m.loading {
					return m, nil
				}
				m.loading, m.message = true, ""
				return m, m.reload()
			}
		}
		if m.view != 2 {
			if msg.String() == "m" {
				if row := m.selected(); row != nil && row.canReply() {
					m.recipient = row
					m.message = ""
					m.draft.Reset()
					m.draft.Prompt = "› "
					m.draft.CharLimit = 0
					m.draft.Width = max(1, m.width-3)
					return m, m.draft.Focus()
				}
			}
			if m.detail {
				switch msg.String() {
				case "esc":
					m.detail = false
					m.updateInspector()
					return m, nil
				case "enter", "l", "s", "f", "p", "o", "v", "g", "t":
					return m.activate(msg.String())
				}
				var cmd tea.Cmd
				m.inspector, cmd = m.inspector.Update(msg)
				return m, cmd
			}
			switch msg.String() {
			case "esc":
				m.search.Reset()
				m.selection = 0
				m.updateInspector()
			case "enter":
				if m.selected() != nil {
					m.detail = true
					m.updateInspector()
				}
			case "left", "right":
				if msg.String() == "left" {
					m.switchView((m.view + 2) % 3)
				} else {
					m.switchView((m.view + 1) % 3)
				}
			case "j", "down":
				m.selection = min(m.selection+1, max(0, len(m.rows())-1))
				m.updateInspector()
			case "k", "up":
				m.selection = max(0, m.selection-1)
				m.updateInspector()
			case "i":
				m.preview = !m.preview
				m.updateInspector()
			case "pgup", "pgdown", "ctrl+u", "ctrl+d":
				var cmd tea.Cmd
				m.inspector, cmd = m.inspector.Update(msg)
				return m, cmd
			case "/":
				m.searching = true
				return m, m.search.Focus()
			case "l", "s", "f", "p", "o", "v", "g", "t":
				return m.activate(msg.String())
			}
			return m, nil
		}
	}
	if m.view == 2 {
		next, cmd := m.board.Update(message)
		m.board = next.(model)
		return m, cmd
	}
	if m.recipient != nil {
		var cmd tea.Cmd
		m.draft, cmd = m.draft.Update(message)
		return m, cmd
	}
	if m.searching {
		var cmd tea.Cmd
		m.search, cmd = m.search.Update(message)
		return m, cmd
	}
	return m, nil
}

func (m center) boxSizes() (int, int, int, int) {
	body := max(0, m.height-6)
	if m.detail {
		return 0, 0, m.width, body
	}
	if !m.preview {
		return m.width, body, 0, 0
	}
	if m.width >= 100 {
		side := m.width * 3 / 5
		return m.width - side - 3, body, side, body
	}
	if body >= 10 {
		sideRows := body * 3 / 5
		return m.width, body - sideRows - 1, m.width, sideRows
	}
	return m.width, body, 0, 0
}

func (m *center) updateInspector() {
	_, _, width, height := m.boxSizes()
	m.inspector.Width, m.inspector.Height = max(1, width), height
	m.inspector.GotoTop()
	row := m.selected()
	if row == nil {
		m.inspector.SetContent("Select an item to see its target.")
		return
	}
	lines := []string{row.Title, centerStatus(row.Status) + " · " + centerLocation(*row)}
	if row.canRead() {
		lines = []string{"Conversation", m.conversation.source}
		if lines[1] == "" {
			lines[1] = row.Agent
		}
		if m.detail {
			lines[0] = row.Title
			lines[1] = centerLocation(*row) + " · " + lines[1]
			for _, event := range slices.Backward(m.conversation.events[max(0, len(m.conversation.events)-32):]) {
				lines = append(lines, "", event.role)
				lines = append(lines, strings.Split(event.text, "\n")...)
			}
		} else {
			latest := make([]exchange, 0, 4)
			seen := map[string]bool{}
			for _, event := range slices.Backward(m.conversation.events) {
				if !seen[event.role] {
					latest = append(latest, event)
					seen[event.role] = true
				}
			}
			if !seen["Agent"] && row.lastReply != "" {
				latest = append(latest, exchange{"Last reply", row.lastReply})
			}
			if !seen["You"] && row.capture != "" && row.Title != "" {
				latest = append(latest, exchange{"Session", row.Title})
			}
			spacious := height >= 16
			linesPerEvent := max(1, (height-2)/max(1, len(latest)))
			for _, event := range latest {
				body := strings.Join(strings.Fields(clean(event.text)), " ")
				if spacious {
					lines = append(lines, "", event.role)
					textLines := strings.Split(ansi.Wrap(body, max(1, width), ""), "\n")
					n := min(len(textLines), max(1, linesPerEvent-2))
					if n < len(textLines) {
						textLines[n-1] = ansi.Truncate(textLines[n-1], max(1, width-1), "") + "…"
					}
					lines = append(lines, textLines[:n]...)
				} else {
					budget := max(12, width*min(3, linesPerEvent)-12)
					lines = append(lines, event.role+"  "+ansi.Truncate(body, budget, "…"))
				}
			}
		}
		if len(m.conversation.events) == 0 {
			if m.detail && row.lastReply != "" {
				lines = append(lines, "Agent  "+row.lastReply)
			}
			if m.transcriptErr != "" {
				lines = append(lines, "Transcript unavailable · "+m.transcriptErr)
			} else if m.conversation.source == "" {
				lines = append(lines, "Reading session…")
			} else {
				lines = append(lines, "No messages yet")
			}
		}
	} else if row.SessionID == "" && row.Agent != "" && row.Reason == "" {
		lines = append(lines, "No linked session")
	}
	if row.Reason != "" {
		lines = append(lines, "Activity  "+row.Reason)
	}
	if row.Since > 0 {
		lines = append(lines, time.Unix(row.Since, 0).Local().Format("Jan 2 15:04"))
	}
	if row.Request != "" && row.Request != row.Title {
		lines = append(lines, "Latest captured request", row.Request)
	}
	if m.detail {
		lines = append(lines, "", strings.Join(m.actionHints(*row, m.data.findTask(row.TaskID)), "   "))
	}
	c := m.data.findTask(row.TaskID)
	if c != nil {
		lines = append(lines, "Task: "+c.Task.Description)
		if c.Task.PullRequest != "" {
			lines = append(lines, c.Task.PullRequest)
		}
	}
	if m.detail {
		if checkout := row.checkout(); checkout != "" {
			lines = append(lines, "", checkout)
		}
		if row.SessionID != "" {
			lines = append(lines, "Session  "+row.SessionID)
		}
	}
	for i, line := range lines {
		lines[i] = ansi.Wrap(clean(line), max(1, width), "")
		switch {
		case i == 0:
			lines[i] = title.Render(lines[i])
		case line == "You" || line == "Agent" || line == "Tool" || line == "Terminal" || line == "Last reply" || line == "Session" || line == "Transcript":
			lines[i] = accent.Render(lines[i])
		case i == 1 || line == "Latest captured request":
			lines[i] = muted.Render(lines[i])
		}
	}
	m.inspector.SetContent(strings.Join(lines, "\n"))
}

func (m center) View() string {
	if m.width < 10 || m.height < 7 {
		return cell.Truncate("Enlarge pane · q quit", max(1, m.width))
	}
	name, scope := "Agent Command Center", areaLabelForScope(centerScopes[m.scope])
	header := title.Render(cell.Truncate(name, m.width))
	if gap := m.width - cell.Width(name) - cell.Width(scope) - 2; gap >= 2 {
		header += strings.Repeat(" ", gap) + muted.Render("  "+scope)
	}
	tabNames := []string{"1 Agents", "2 This workspace", "3 Task board"}
	if m.width < 40 {
		tabNames = []string{"1 Agents", "2 Local", "3 Board"}
	}
	tabs := make([]string, len(tabNames))
	for i, label := range tabNames {
		if i == m.view {
			tabs[i] = accent.Underline(true).Render(label)
		} else {
			tabs[i] = muted.Render(label)
		}
	}
	navigation := cell.Truncate(strings.Join(tabs, "   "), m.width)
	if m.view == 2 {
		return header + "\n" + navigation + "\n" + m.board.View()
	}
	context := "Sessions"
	if m.view == 1 {
		context = "Origin: " + m.data.origin.Pane.Workspace
		if m.data.origin.Address == "" {
			context = "Origin pane is unavailable"
		}
	}
	if m.view == 0 && len(m.data.hosts) > 0 {
		var hosts []string
		for _, host := range m.data.hosts {
			state := host.State
			if state == "fresh" {
				state = "online"
			}
			hosts = append(hosts, host.Host+" "+state)
		}
		context = fmt.Sprintf("%d sessions   %s", len(m.rows()), strings.Join(hosts, " · "))
	}
	if m.searching || m.search.Value() != "" {
		context = m.search.View()
	}
	listWidth, listHeight, previewWidth, previewHeight := m.boxSizes()
	var body string
	if m.detail {
		body = m.inspector.View()
	} else {
		list := m.centerList(listWidth, listHeight)
		body = list
		if previewHeight > 0 {
			preview := m.inspector.View()
			if previewWidth < m.width {
				dividers := slices.Repeat([]string{muted.Render(" │ ")}, listHeight)
				body = lipgloss.JoinHorizontal(lipgloss.Top, list, strings.Join(dividers, "\n"), preview)
			} else {
				body = list + "\n" + muted.Render(strings.Repeat("─", m.width)) + "\n" + preview
			}
		}
	}
	notice := m.message
	if notice == "" && m.captures.err != nil {
		notice = "Captured sessions: " + m.captures.err.Error()
	}
	if notice == "" && len(m.data.errors) > 0 {
		notice = m.data.errors[0]
	}
	primary := "Enter details"
	footer := "↑↓ Select  ·  [ ] Views  ·  Tab scope  ·  / Filter  ·  i Preview  ·  r Refresh  ·  q Quit"
	if m.width < 65 {
		footer = "↑↓ Select  [ ] Views  Tab scope  / Filter  r Refresh"
	}
	if m.detail {
		primary = "Esc back"
		if row := m.selected(); row != nil {
			if actions := m.actions(*row, m.data.findTask(row.TaskID)); len(actions) > 0 {
				primary += "  ·  Enter " + actions[0].title
			}
		}
		footer = "↑↓ Scroll  ·  [ ] Views  ·  r Refresh  ·  q Quit"
	} else if row := m.selected(); row != nil {
		if actions := m.actions(*row, m.data.findTask(row.TaskID)); len(actions) > 0 {
			primary += "  ·  " + actions[0].key + " " + actions[0].title
		}
	} else {
		primary = "r Refresh  ·  q Quit"
	}
	if row := m.selected(); row != nil && row.canReply() {
		primary = "m Reply  ·  " + primary
	}
	if m.recipient != nil {
		primary = m.draft.View()
		footer = "Enter queue reply  ·  Esc discard"
		context = "Reply to " + m.recipient.Agent + " · " + clean(m.recipient.Title) + " · " + m.recipient.SessionID
		if m.sending {
			footer = "Queueing reply…"
		}
	}
	return strings.Join([]string{header, navigation, muted.Render(cell.Truncate(context, m.width)), body,
		warning.Render(cell.Truncate(clean(notice), m.width)), accent.Render(cell.Truncate(primary, m.width)),
		muted.Render(cell.Truncate(footer, m.width))}, "\n")
}

func centerLocation(row centerRow) string {
	var fields []string
	repo := row.Repo
	if filepath.IsAbs(repo) {
		repo = filepath.Base(repo)
	}
	if row.Branch != "" {
		repo += "@" + row.Branch
	}
	for _, value := range []string{row.Agent, repo, row.Workspace, row.Host, areaLabel(row.Area)} {
		if value != "" {
			fields = append(fields, clean(value))
		}
	}
	return strings.Join(fields, " · ")
}

func (m center) centerList(width, height int) string {
	rows := m.rows()
	var lines []string
	selectedLine := 0
	group := ""
	roomForDetails := width >= 30 && height >= 6
	for i, row := range rows {
		status := centerStatus(row.Status)
		if row.Status == "saved" || row.Status == "done" {
			status = "Recent sessions"
		}
		if group != status {
			group = status
			lines = append(lines, muted.Render(cell.Truncate("  "+clean(status), width)))
		}
		name := clean(row.Title)
		if row.Request != "" {
			name = clean(row.Request)
		}
		if i == m.selection {
			selectedLine = len(lines)
			lines = append(lines, accent.Reverse(true).Width(width).Render(cell.Truncate(" › "+name, width)))
		} else {
			lines = append(lines, cell.Truncate("   "+name, width))
		}
		if roomForDetails {
			metadata := centerLocation(row)
			if row.Since > 0 {
				metadata = time.Unix(row.Since, 0).Local().Format("Jan 2 15:04") + " · " + metadata
			}
			if row.Reason != "" {
				metadata += "  ·  " + row.Reason
			}
			lines = append(lines, muted.Render(cell.Truncate("   "+clean(metadata), width)))
		}
	}
	if len(lines) == 0 {
		message := "No matching items."
		if m.loading {
			message = "Loading sessions and tasks…"
		}
		lines = append(lines, muted.Render(cell.Truncate(message, width)))
	}
	start := max(0, selectedLine-height+1)
	return lipgloss.NewStyle().Width(width).Height(height).Render(strings.Join(lines[start:min(len(lines), start+height)], "\n"))
}

func areaLabelForScope(scope string) string {
	if scope == "all" {
		return "All"
	}
	return areaLabel(scope)
}

func (m center) activate(key string) (tea.Model, tea.Cmd) {
	row := m.selected()
	if row == nil {
		return m, nil
	}
	c := m.data.findTask(row.TaskID)
	actions := m.actions(*row, c)
	if key == "enter" && len(actions) > 0 {
		key = actions[0].key
	}
	for _, action := range actions {
		if action.key == key {
			return m, action.run
		}
	}
	return m, nil
}

type centerAction struct {
	key, title string
	run        tea.Cmd
}

func (m center) actionHints(row centerRow, c *card) []string {
	var hints []string
	for i, action := range m.actions(row, c) {
		key := action.key
		if i == 0 && m.detail {
			key = "Enter"
		}
		hints = append(hints, key+" "+action.title)
	}
	return hints
}

func execCenter(binary string, args ...string) tea.Cmd {
	return func() tea.Msg {
		_, _, err := runCommand(binary, args...)
		if err != nil {
			return centerMessage{err.Error()}
		}
		return centerMessage{}
	}
}

func (m center) actions(row centerRow, c *card) []centerAction {
	var actions []centerAction
	if paneAddress.MatchString(row.Address) && (row.Host == "local" || hostAlias.MatchString(row.Host)) {
		args := []string{"attention", "--focus", row.Address}
		if row.Host != "local" {
			args = append(args, row.Host)
		}
		actions = append(actions, centerAction{"l", "Focus pane", execCenter("agents", args...)})
	}
	if row.saved != "" {
		actions = append(actions, centerAction{"s", "Resume saved session", execCenter("agent-workspace", "resume", row.saved)})
	} else if row.capture != "" && row.Status == "saved" && row.Host == "local" && row.source == nil {
		cmd := exec.Command("atuin", "threads", "resume", "--as-is", "--", row.capture)
		actions = append(actions, centerAction{"s", "Resume session", tea.ExecProcess(cmd, centerProcessResult)})
	}
	if row.source != nil && row.SessionID != "" && row.Status != "offline" {
		for _, capability := range []struct{ operation, key, title string }{
			{"resume", "s", "Resume saved session"}, {"transcript", "t", "Read transcript in Leaf"},
		} {
			if _, ok := row.source.Actions["agent-center."+capability.operation]; !ok {
				continue
			}
			actions = append(actions, centerAction{capability.key, capability.title, func() tea.Msg {
				output, err := centerProviderAction(*row.source, capability.operation, row.SessionID)
				if err != nil {
					return centerMessage{err.Error()}
				}
				if capability.operation == "transcript" {
					var markdown string
					if err := json.Unmarshal(output, &markdown); err != nil {
						return centerMessage{err.Error()}
					}
					return centerDocument(markdown)
				}
				return centerMessage{}
			}})
		}
	}
	if row.Host == "local" {
		review, plan := centerLinks(row, c)
		pane := os.Getenv("WEZTERM_PANE")
		sizing := []string{}
		if m.fullscreen {
			sizing = []string{"--fullscreen"}
		}
		if strings.HasPrefix(review, "review://") && pane != "" {
			actions = append(actions, centerAction{"f", "Review saved turn", func() tea.Msg {
				resolved, err := readJSON[struct {
					Directory string `json:"directory"`
					Turn      string `json:"turn"`
				}]("agent-review-link", "--resolve", "--json", review)
				if err != nil {
					return centerMessage{err.Error()}
				}
				if resolved.Turn == "" {
					return centerMessage{"The link does not identify a saved turn."}
				}
				args := append([]string{"shortcut", "nvim", "review", "--pane-id", pane, "--cwd", resolved.Directory, "--turn", resolved.Turn}, sizing...)
				return execCenter("ty", args...)()
			}})
		}
		if filepath.IsAbs(plan) && filepath.Ext(plan) == ".md" && pane != "" {
			args := append([]string{"shortcut", "leaf", "plan", "--pane", pane, "--cwd", filepath.Dir(plan)}, sizing...)
			actions = append(actions, centerAction{"p", "Open plan in Leaf", execCenter("ty", append(args, "--", plan)...)})
		}
	}
	if c != nil {
		if c.Attempt != nil && c.Attempt.PueueID != nil {
			actions = append(actions, centerAction{"o", "Queue logs", tea.ExecProcess(exec.Command("task-queue", "logs", c.Attempt.ID, "--pager"), centerProcessResult)})
		}
		if githubPullRequest.MatchString(c.Task.PullRequest) {
			action := centerAction{"g", "Open PR in Leaf", tea.ExecProcess(exec.Command("leaf", "pr", c.Task.PullRequest), centerProcessResult)}
			if row.Status == "Review" {
				actions = slices.Insert(actions, 0, action)
			} else {
				actions = append(actions, action)
			}
		}
		actions = append(actions, centerAction{"v", "Read handoff in Leaf", func() tea.Msg {
			document := "# " + c.Task.Description + "\n\n"
			for _, note := range c.Task.Annotations {
				document += note.Description + "\n\n"
			}
			return centerDocument(document)
		}})
	}
	return actions
}

func centerLinks(row centerRow, c *card) (string, string) {
	review, plan := row.Review, row.Plan
	if c == nil {
		return review, plan
	}
	for _, note := range slices.Backward(c.Task.Annotations) {
		for _, line := range strings.Split(note.Description, "\n") {
			if plan == "" {
				if value, ok := strings.CutPrefix(strings.TrimSpace(line), "Plan: "); ok {
					plan = strings.Trim(value, "<>` ")
				}
			}
			if review == "" {
				for _, field := range strings.Fields(line) {
					value := strings.Trim(field, "<>`.,)")
					if strings.HasPrefix(value, "review://") && strings.Contains(value, "?turn=") {
						review = value
						break
					}
				}
			}
		}
	}
	return review, plan
}

type centerDocument string

func centerProcessResult(err error) tea.Msg {
	if err != nil {
		return centerMessage{err.Error()}
	}
	return centerMessage{}
}
