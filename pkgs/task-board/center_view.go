package main

import (
	"fmt"
	"path/filepath"
	"slices"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"
	"github.com/charmbracelet/lipgloss"
	"github.com/charmbracelet/x/ansi"
	"github.com/roshbhatia/go-utils/cell"
)

const centerHeaderRows = 3

func (m center) boxSizes() (int, int, int, int) {
	body := max(0, m.height-centerHeaderRows-3)
	if m.detail || m.keyHelp {
		return 0, 0, m.width, body
	}
	if !m.preview {
		return m.width, body, 0, 0
	}
	if m.width >= 100 {
		list := min(64, m.width*2/5)
		if m.listColumns != 0 {
			list = min(max(24, m.listColumns), m.width-3-24)
		}
		return list, body, m.width - list - 3, body
	}
	if body >= 10 {
		list := body - body*3/5 - 1
		if m.listRows != 0 {
			list = min(max(3, m.listRows), body-1-3)
		}
		return m.width, list, m.width, body - list - 1
	}
	return m.width, body, 0, 0
}

func (m center) updateMouse(msg tea.MouseMsg) (tea.Model, tea.Cmd) {
	if msg.Action == tea.MouseActionRelease {
		m.draggingDivider = false
		return m, nil
	}
	listWidth, listHeight, previewWidth, previewHeight := m.boxSizes()
	y := msg.Y - centerHeaderRows
	if m.view == 2 || previewHeight == 0 {
		return m, nil
	}
	sideBySide := previewWidth < m.width
	if tea.MouseEvent(msg).IsWheel() {
		overPreview := m.detail || m.keyHelp || (sideBySide && msg.X >= listWidth+3) || (!sideBySide && y > listHeight)
		if overPreview && y >= 0 && y < m.height-centerHeaderRows-3 {
			var cmd tea.Cmd
			m.inspector, cmd = m.inspector.Update(msg)
			return m, cmd
		}
		return m, nil
	}
	if m.detail || m.keyHelp || msg.Button != tea.MouseButtonLeft {
		return m, nil
	}
	if msg.Action == tea.MouseActionPress {
		m.draggingDivider = y == listHeight && !sideBySide
		if sideBySide {
			m.dividerOffset = msg.X - listWidth
			m.draggingDivider = m.dividerOffset >= 0 && m.dividerOffset < 3 && y >= 0 && y < listHeight
		}
	} else if msg.Action == tea.MouseActionMotion && m.draggingDivider {
		if sideBySide {
			m.listColumns = max(1, msg.X-m.dividerOffset)
		} else {
			m.listRows = max(1, y)
		}
		offset := m.inspector.YOffset
		m.updateInspector()
		m.inspector.SetYOffset(offset)
	}
	return m, nil
}

// The most recent user message starts a new turn. Earlier replies and tools
// belong to the transcript even when the new turn has no response yet.
func currentTurn(events []exchange) (request, reply, tool, output string) {
	for _, event := range events {
		switch event.role {
		case "You":
			request, reply, tool, output = event.text, "", "", ""
		case "Agent":
			reply = event.text
		case "Tool":
			tool = event.text
		case "Transcript", "Terminal":
			output = event.text
		}
	}
	return
}

func previewExcerpt(body string, width, limit int) string {
	var lines []string
	for _, line := range strings.Split(strings.TrimSpace(body), "\n") {
		lines = append(lines, strings.Split(ansi.Wrap(clean(line), width, ""), "\n")...)
		if len(lines) > limit {
			break
		}
	}
	if len(lines) > limit {
		lines = lines[:limit]
		lines[limit-1] = cell.Truncate(strings.TrimRight(lines[limit-1], " "), max(1, width-1)) + "…"
	}
	return strings.Join(lines, "\n")
}

func (m *center) updateInspector() {
	_, _, w, height := m.boxSizes()
	width := max(1, min(80, w))
	m.inspector.Width, m.inspector.Height = max(1, w), height
	m.inspector.GotoTop()
	row := m.selected()
	if m.keyHelp {
		lines := []string{"Keyboard shortcuts", "", "↑/↓ or j/k    Select a session or scroll details", "Enter         Attach to a live session or open details", "d             Open details", "s             Resume the selected saved session", "Esc           Back", "/             Search sessions", "[ / ]         Previous / next view", "Tab           Change work or personal scope", "i             Toggle preview", "PgUp/PgDn     Scroll preview", "r             Refresh sessions", "q             Quit"}
		lines = append(lines, "b             Open native Atuin Threads on the selected machine")
		if m.view == 0 {
			lines = append(lines, "@             Change machine", "h             Show or hide older sessions")
		}
		if row != nil {
			hints := m.actionHints(*row, m.data.findTask(row.TaskID))
			if row.canReply() {
				hints = append(hints, "m Reply")
				if m.conversation.input.id != "" {
					hints = append(hints, "a Answer request")
				}
			}
			if len(hints) > 0 {
				lines = append(lines, "", "Selected session", strings.Join(hints, "    "))
			}
		}
		m.inspector.SetContent(ansi.Wrap(strings.Join(lines, "\n"), max(1, w), ""))
		return
	}
	if row == nil {
		m.inspector.SetContent("")
		return
	}
	if !m.detail {
		request, reply, tool, output := currentTurn(m.conversation.events)
		if request == "" {
			request = row.Request
		}
		label := "Your request"
		if request == "" {
			label, request = "Session", row.Title
		}
		heading := row.Agent
		if repo := filepath.Base(row.checkout()); repo != "" && repo != "." {
			if heading != "" {
				heading = repo + " / " + heading
			} else {
				heading = repo
			}
		}
		if row.Host != "" {
			heading += " · " + row.Host
		}
		if row.messages > 0 {
			heading += fmt.Sprintf(" · %d msgs", row.messages)
		}
		if heading == "" {
			heading = centerStatus(row.Status)
		}
		lines := []string{title.Render(cell.Truncate(clean(heading), width))}
		if n := len(m.pending[row.sessionKey()]); n > 0 {
			lines = append(lines, warning.Render(cell.Truncate(fmt.Sprintf("Reply queued · %d awaiting pickup", n), width)))
		}

		// Keep the task and response visible together in a stacked preview.
		roomy := height >= 15
		section := func(label, body string, limit int) {
			if strings.TrimSpace(body) == "" {
				return
			}
			if roomy {
				lines = append(lines, "", title.Render(label), previewExcerpt(body, width, limit))
				return
			}
			const labelWidth = 14
			excerpt := previewExcerpt(strings.Join(strings.Fields(body), " "), max(1, width-labelWidth), min(limit, 2))
			lines = append(lines, muted.Render(fmt.Sprintf("%-*s", labelWidth, label))+strings.ReplaceAll(excerpt, "\n", "\n"+strings.Repeat(" ", labelWidth)))
		}
		replyLines := max(2, min(8, height/3))
		if (row.Status == "waiting" || row.Status == "failed") && row.Reason != "" {
			section(centerStatus(row.Status), row.Reason, 4)
		}
		if row.Status == "waiting" && reply != "" {
			section("Latest reply", reply, replyLines)
			section(label, request, 3)
		} else {
			section(label, request, 3)
			section("Latest reply", reply, replyLines)
		}
		if tool != "" {
			section("Latest tool", tool, 2)
		}
		if row.Reason != "" && row.Reason != tool && row.Status != "waiting" && row.Status != "failed" {
			section("Activity", row.Reason, 2)
		}
		section("Output", output, 6)
		if m.transcriptErr != "" {
			key := "Enter"
			if row.attachable() {
				key = "d"
			}
			lines = append(lines, muted.Render("Transcript unavailable · "+key+" details"))
		} else if row.canRead() && len(m.conversation.events) == 0 && reply == "" {
			hint := "Reading conversation…"
			if m.conversation.source != "" {
				hint = "No messages yet"
			}
			lines = append(lines, muted.Render(hint))
		}
		m.inspector.SetContent(strings.Join(lines, "\n"))
		return
	}
	lines := []string{title.Render(ansi.Wrap(clean(row.Title), width, "")), muted.Render(ansi.Wrap(centerStatus(row.Status)+" · "+centerLocation(*row), width, ""))}
	if row.Reason != "" {
		lines = append(lines, ansi.Wrap("Activity  "+clean(row.Reason), width, ""))
	}
	if row.Request != "" && row.Request != row.Title {
		lines = append(lines, "Latest captured request", ansi.Wrap(clean(row.Request), width, ""))
	}
	if c := m.data.findTask(row.TaskID); c != nil {
		lines = append(lines, ansi.Wrap("Task  "+clean(c.Task.Description), width, ""))
		if c.Task.PullRequest != "" {
			lines = append(lines, ansi.Wrap(clean(c.Task.PullRequest), width, ""))
		}
	}
	if m.transcriptErr != "" {
		lines = append(lines, ansi.Wrap(clean(m.transcriptErr), width, ""))
	}
	if m.conversation.source != "" {
		lines = append(lines, muted.Render(clean(m.conversation.source)))
	}
	for _, event := range slices.Backward(m.conversation.events[max(0, len(m.conversation.events)-32):]) {
		lines = append(lines, "", accent.Render(event.role))
		for _, line := range strings.Split(event.text, "\n") {
			lines = append(lines, ansi.Wrap(clean(line), width, ""))
		}
	}
	if row.Since > 0 {
		lines = append(lines, muted.Render("Activity recorded  "+time.Unix(row.Since, 0).Local().Format("Jan 2, 2006 15:04")))
	}
	if len(m.conversation.events) == 0 && row.lastReply != "" {
		lines = append(lines, "", "Last captured reply", ansi.Wrap(clean(row.lastReply), width, ""))
	}
	for _, meta := range []string{row.checkout(), row.SessionID} {
		if meta != "" {
			lines = append(lines, muted.Render(ansi.Wrap(clean(meta), width, "")))
		}
	}
	m.inspector.SetContent(strings.Join(lines, "\n"))
}

func (m center) View() string {
	if m.width < 10 || m.height < 7 {
		return cell.Truncate("Enlarge pane · q quit", max(1, m.width))
	}
	scope := "Scope · " + areaLabelForScope(centerScopes[m.scope])
	header := title.Render("Agent Command Center")
	if m.view == 0 {
		machine := m.machine
		if machine == "" {
			machine = "All"
		}
		header += "    Machine · " + machine
	}
	header = cell.Truncate(header+"    "+muted.Render(scope), m.width)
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
	rows := m.matchingRows()
	waiting, running, history := 0, 0, 0
	for _, row := range rows {
		switch row.Status {
		case "waiting":
			waiting++
		case "working":
			running++
		case "saved", "done":
			history++
		}
	}
	needsInput := fmt.Sprintf("Needs input  %d", waiting)
	if waiting > 0 {
		needsInput = warning.Bold(true).Render(needsInput)
	}
	context := fmt.Sprintf("%s    Running  %d    History  %d", needsInput, running, history)
	if m.loading && len(m.data.hosts) == 0 {
		context = fmt.Sprintf("Checking live sessions…    History  %d", history)
	} else if m.loading {
		context += "    Refreshing…"
	}
	if m.view == 1 {
		context = m.data.origin.Pane.Workspace + "   ·   " + context
		if m.data.origin.Address == "" {
			context = "Origin pane unavailable"
		}
	}
	for _, host := range m.data.hosts {
		if host.State != "fresh" && host.State != "" && (m.machine == "" || host.Host == m.machine) {
			context += "    " + clean(host.Host+" "+host.State)
		}
	}
	if m.searching || m.search.Value() != "" {
		context = m.search.View()
	}
	listWidth, listHeight, previewWidth, previewHeight := m.boxSizes()
	var body string
	if m.detail || m.keyHelp {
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
	if notice == "" {
		for _, host := range append([]string{"local"}, m.machines...) {
			if result, ok := m.captures[host]; ok && result.err != nil && (m.machine == "" || m.machine == host) {
				notice = "Threads unavailable on " + host
				if m.machine == host {
					notice += " · " + result.err.Error()
				}
				break
			}
		}
	}
	if notice == "" && len(m.data.errors) > 0 {
		notice = m.data.errors[0]
	}
	primary := "Enter details"
	footer := "↑↓ Select    / Search    b Threads    ? Keys"
	if m.view == 0 {
		footer = "↑↓ Select    / Search    @ Machine    b Threads    ? Keys"
	}
	if m.view == 0 && history > recentSessions && !m.searching && m.search.Value() == "" {
		action := "h All history"
		if m.allHistory {
			action = "h Less history"
		}
		footer = "↑↓ Select    / Search    @ Machine    b Threads    " + action + "    ? Keys"
		if m.width < 55 {
			footer = "/ Search   @ Machine   b Threads   ? Keys"
		}
	}
	if m.detail {
		primary = "Esc back"
		if row := m.selected(); row != nil {
			if actions := m.actions(*row, m.data.findTask(row.TaskID)); len(actions) > 0 && actions[0].key != "s" {
				primary += "  ·  Enter " + actions[0].title
			}
		}
		footer = "↑↓ Scroll    ? Keys"
	} else if row := m.selected(); row != nil && row.primaryTerminal() != "" {
		primary = "Enter " + row.primaryTerminal() + "  ·  d Details"
	} else if row := m.selected(); row != nil {
		if actions := m.actions(*row, m.data.findTask(row.TaskID)); len(actions) > 0 {
			primary += "  ·  " + actions[0].key + " " + actions[0].title
		}
	} else {
		primary = "r Refresh  ·  q Quit"
	}
	if row := m.selected(); row != nil && row.canReply() {
		primary = "m Reply  ·  " + primary
		if m.conversation.input.id != "" {
			primary = "a Answer request  ·  " + primary
		}
	}
	if m.keyHelp {
		context = ""
		primary = "Esc back"
		footer = "↑↓ Scroll"
	}
	if m.searching {
		primary = "Enter apply    Esc close"
		footer = "Type to search all sessions"
	}
	if m.recipient != nil {
		primary = m.draft.View()
		footer = "Enter queue reply  ·  Esc discard"
		context = "Reply to " + m.recipient.Agent + " on " + m.recipient.Host + " · " + clean(m.recipient.Title) + " · " + m.recipient.SessionID
		if m.answering.id != "" {
			context = m.recipient.Reason
			footer = m.answering.hint + "  ·  Enter submit  ·  Esc discard"
		}
		if m.sending {
			footer = m.message
		}
	}
	return strings.Join([]string{header, navigation, cell.Truncate(context, m.width), body,
		warning.Render(cell.Truncate(clean(notice), m.width)), accent.Render(cell.Truncate(primary, m.width)),
		cell.Truncate(footer, m.width)}, "\n")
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
			style := title
			if status == "Needs input" {
				style = warning.Bold(true)
			}
			if len(lines) > 0 && height >= 16 {
				lines = append(lines, "")
			}
			lines = append(lines, style.Render(cell.Truncate("  "+clean(status), width)))
		}
		name := clean(row.Title)
		if name == "" && row.Request != "" {
			name = clean(row.Request)
		}
		if width >= 18 {
			state := centerStatus(row.Status)
			room := width - 6 - cell.Width(state)
			if room >= 5 {
				name = cell.Truncate(name, room) + " · " + state
			}
		}
		if i == m.selection {
			selectedLine = len(lines)
			lines = append(lines, accent.Render(cell.Truncate(" › "+name, width)))
		} else {
			lines = append(lines, cell.Truncate("   "+name, width))
		}
		if roomForDetails {
			var fields []string
			repo := filepath.Base(row.checkout())
			if repo == "." || repo == "" {
				repo = row.Workspace
			}
			for _, field := range []string{row.Host, row.Agent, repo} {
				if field != "" {
					fields = append(fields, field)
				}
			}
			if row.Area == "work" || row.Area == "personal" {
				fields = append(fields, areaLabel(row.Area))
			}

			if row.Since > 0 {
				fields = append(fields, time.Unix(row.Since, 0).Local().Format("Jan 2"))
			}
			metadata := strings.Join(fields, " · ")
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
