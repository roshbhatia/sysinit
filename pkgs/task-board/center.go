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
)

type sessionKey struct{ host, agent, id, provider, checkout string }

func (r centerRow) sessionKey() sessionKey {
	key := sessionKey{host: r.Host, agent: r.Agent, id: r.SessionID}
	if r.source != nil {
		key.provider = r.source.Name
	} else if checkoutScopedHarness(r.Agent) && filepath.IsAbs(r.checkout()) {
		key.checkout = filepath.Clean(r.checkout())
	}
	return key
}

type turnObservation struct{ status, reason string }

type center struct {
	observations     map[sessionKey]turnObservation
	pending          map[sessionKey][]observedMessage
	origin           string
	title            string
	fullscreen       bool
	data             centerData
	loads            map[string]sessionSourceLoaded
	loadID           uint64
	screen           centerSessionScreen
	screenID         uint64
	board            model
	view, scope      int
	width, height    int
	listColumns      int
	listRows         int
	draggingDivider  bool
	dividerOffset    int
	selection        int
	missingSelection *centerRow
	search           textinput.Model
	searching        bool
	allHistory       bool
	machine          string
	machines         []string
	selectionTouched bool
	keyHelp          bool
	detail           bool
	preview          bool
	loading          bool
	message          string
	inspector        viewport.Model
	conversation     conversation
	transcriptErr    string
	generation       uint64
	draft            textinput.Model
	recipient        *centerRow
	answering        inputRequest
	sending          bool
	opening          bool
}

type centerMessage struct{ text string }
type centerTerminal []string

var centerScopes = []string{"all", "work", "personal", "unclassified"}

func newCenter(origin, title string, fullscreen bool) center {
	search := textinput.New()
	search.Prompt = "/ "
	boardSearch := textinput.New()
	boardSearch.Prompt = "/ "
	return center{
		observations: map[sessionKey]turnObservation{}, pending: map[sessionKey][]observedMessage{},
		machines: centerHosts(), loads: map[string]sessionSourceLoaded{}, origin: origin, title: title, fullscreen: fullscreen, width: 80, height: 24,
		loading: true, preview: true, draft: textinput.New(), search: search, inspector: viewport.New(32, 6),
		board: model{
			filters: filters{All: true, Context: "none", Workspaces: true},
			input:   boardSearch, notes: viewport.New(80, 20), busy: true,
		},
	}
}

func (m center) Init() tea.Cmd {
	if m.title != "" {
		return tea.Batch(tea.SetWindowTitle(m.title), m.reload())
	}
	return m.reload()
}

func (m center) selected() *centerRow {
	rows := m.rows()
	if m.selection < 0 || len(rows) == 0 {
		return nil
	}
	return &rows[min(m.selection, len(rows)-1)]
}

const recentSessions = 6

func (m center) rows() []centerRow {
	rows := m.matchingRows()
	if m.view != 0 || m.allHistory || m.searching || strings.TrimSpace(m.search.Value()) != "" {
		return rows
	}
	history := 0
	return slices.DeleteFunc(rows, func(row centerRow) bool {
		if (row.Status == "saved" || row.Status == "done") && !row.isRuntime() {
			history++
			return history > recentSessions
		}
		return false
	})
}

func (m center) matchingRows() []centerRow {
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
		// A saved transcript can end mid-turn. Only a live row can acquire a
		// running or waiting badge from its transcript.
		if row.Status != "saved" && row.Status != "offline" {
			if turn, ok := m.observations[row.sessionKey()]; ok {
				row.Status, row.Reason = turn.status, turn.reason
			}
			if len(m.pending[row.sessionKey()]) > 0 && row.Status != "waiting" {
				row.Status, row.Reason = "queued", ""
			}
		}

		switch m.view {
		case 0:
			if (centerRank(row.Status) == 5 || row.Status == "Review") && !row.isRuntime() {
				continue
			}
		case 1:
			if !row.inSession(m.data.origin) && !matchingTasks[row.TaskID] && (row.remote || !sameCheckout(row.checkout(), directory)) {
				if c := m.data.findTask(row.TaskID); c == nil || !sameCheckout(c.Task.Repo, directory) {
					continue
				}
			}
		}
		rows = append(rows, row)
	}

	if m.view == 1 {
		for _, lane := range m.data.board.Lanes {
			for _, card := range lane.Cards {
				status := lane.Name
				if !matchingTasks[card.Task.UUID] && !sameCheckout(card.Task.Repo, directory) &&
					(card.Attempt == nil || !sameCheckout(card.Attempt.Cwd, directory)) {
					continue
				}
				rows = append(rows, centerRow{
					ID: card.Task.UUID, Title: card.Task.Description, Host: "local", TaskID: card.Task.UUID,
					Status: status, Area: card.Area, Repo: card.Task.Repo,
				})
			}
		}
	}

	rows = slices.DeleteFunc(rows, func(row centerRow) bool {
		if m.view == 0 && m.machine != "" && m.machine != row.Host {
			return true
		}
		if area != "all" && area != row.Area {
			return true
		}
		if query == "" {
			return false
		}
		value := strings.Join([]string{row.Title, row.Request, row.Host, row.Workspace, row.Agent, row.Status, row.Repo, row.Branch, row.Reason, row.SessionID, sessionRefFor(row)}, " ")
		return !strings.Contains(strings.ToLower(value), query)
	})
	slices.SortStableFunc(rows, func(a, b centerRow) int {
		if a.isRuntime() != b.isRuntime() {
			if a.isRuntime() {
				return 1
			}
			return -1
		}
		if rank := centerRank(a.Status) - centerRank(b.Status); rank != 0 {
			return rank
		}
		return cmp.Compare(b.Since, a.Since)
	})
	return rows
}

func centerRank(status string) int {
	switch status {
	case "waiting", "failed":
		return 0
	case "working", "queued":
		return 1
	case "Review", "available":
		return 2
	case "done":
		return 3
	case "saved", "interrupted", "unknown", "offline":
		return 3
	default:
		return 5
	}
}

func centerStatus(status string) string {
	switch status {
	case "queued":
		return "Reply queued"
	case "unknown":
		return "State unknown"
	case "failed":
		return "Turn failed"
	case "interrupted":
		return "Interrupted"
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
	if m.screen.active() || m.keyHelp || m.view == 2 || (!m.detail && !m.preview) {
		return ""
	}
	if r := m.selected(); r != nil && r.canRead() {
		return strings.Join([]string{sessionRefFor(*r), r.ID, r.Address, r.capture, r.nativePath}, "\x00")
	}
	return ""
}

func (m center) Update(message tea.Msg) (tea.Model, tea.Cmd) {
	before := m.conversationTarget()
	next, cmd := m.update(message)
	n := next.(center)
	if _, key := message.(tea.KeyMsg); key && n.selection >= 0 {
		// An explicit move or filter change can choose a new row before the
		// refreshed sources finish reporting the old one.
		n.missingSelection = nil
	}
	if (m.view == 2) != (n.view == 2) {
		mouseMode := tea.EnableMouseCellMotion
		if n.view == 2 {
			mouseMode = tea.DisableMouse
		}
		cmd = tea.Batch(cmd, mouseMode)
	}
	after := n.conversationTarget()
	if before != after || m.loadID != n.loadID {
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
		for _, discovered := range m.data.rows {
			if sameCenterSelection(discovered, row) {
				row = discovered
				break
			}
		}
		return m, func() tea.Msg {
			data, err := readConversation(row, m.conversation)
			return conversationLoaded{m.generation, data, err}
		}
	case conversationLoaded:
		if msg.generation != m.generation {
			return m, nil
		}
		row := m.selected()
		if row == nil {
			return m, nil
		}
		key := row.sessionKey()
		if row.SessionID != "" && row.source == nil {
			if msg.data.status != "" && row.Status != "saved" && row.Status != "offline" {
				m.observations[key] = turnObservation{msg.data.status, msg.data.reason}
			} else {
				delete(m.observations, key)
			}
			m.pending[key] = slices.DeleteFunc(m.pending[key], func(sent observedMessage) bool {
				return slices.ContainsFunc(msg.data.messages, func(seen observedMessage) bool {
					if sent.id != "" {
						return seen.id == sent.id
					}
					return !seen.at.IsZero() && !seen.at.Before(sent.at.Truncate(time.Millisecond)) && seen.text == sent.text
				})
			})
			// A turn changing state can move its row to another section.
			m.selectRow(*row)
		}
		offset := m.inspector.YOffset
		m.conversation = msg.data
		m.transcriptErr = ""
		if msg.err != nil {
			m.transcriptErr = msg.err.Error()
		}
		m.updateInspector()
		m.inspector.SetYOffset(offset)
		if row.Status == "saved" || row.Status == "offline" {
			return m, nil
		}
		return m, tea.Tick(5*time.Second, func(time.Time) tea.Msg { return conversationPoll(msg.generation) })
	case replyResult:
		m.sending = false
		if msg.err != nil {
			m.message = msg.err.Error()
			return m, nil
		}
		if m.answering.id != "" {
			m.answering, m.recipient, m.message = inputRequest{}, nil, "Answer submitted"
			m.draft.Reset()
			m.conversation.input = inputRequest{}
			m.generation++
			return m, func() tea.Msg { return conversationPoll(m.generation) }
		}
		key := m.recipient.sessionKey()
		if m.recipient.source == nil {
			m.pending[key] = append(m.pending[key], observedMessage{id: msg.messageID, text: m.draft.Value(), at: msg.submitted})
			m.message = ""
		} else {
			m.message = "Reply accepted by " + m.recipient.source.Name
		}
		m.selectRow(*m.recipient)
		m.updateInspector()
		m.recipient = nil
		m.draft.Reset()
		return m, nil
	case sessionSourceLoaded:
		return m.acceptSessionSource(msg)
	case centerScreenLoaded:
		return m.acceptScreen(msg)
	case centerMessage:
		m.message = msg.text
		if m.title != "" {
			return m, tea.SetWindowTitle(m.title)
		}
		return m, nil
	case centerCommand:
		m.opening, m.message = false, ""
		if msg.err != nil {
			m.message = msg.err.Error()
			return m, nil
		}
		if msg.cmd == nil {
			m.message = "Session resumed"
			return m, nil
		}
		return m, tea.ExecProcess(msg.cmd, centerProcessResult)
	case centerTerminal:
		return m, tea.ExecProcess(exec.Command(msg[0], msg[1:]...), centerProcessResult)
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
		m.draggingDivider = false
		m.width, m.height = msg.Width, msg.Height
		m.draft.Width = max(1, m.width-3)
		boardSize := tea.WindowSizeMsg{Width: msg.Width, Height: max(0, msg.Height-2)}
		next, cmd := m.board.Update(boardSize)
		m.board = next.(model)
		m.search.Width = max(1, min(50, m.width-4))
		offset := m.inspector.YOffset
		m.updateInspector()
		if m.screen.active() || m.detail || m.keyHelp {
			m.inspector.SetYOffset(offset)
		}
		return m, cmd
	case tea.MouseMsg:
		if m.screen.active() {
			var cmd tea.Cmd
			m.inspector, cmd = m.inspector.Update(msg)
			return m, cmd
		}
		return m.updateMouse(msg)
	case tea.KeyMsg:
		m.draggingDivider = false
		m.selectionTouched = true
		if msg.String() == "ctrl+c" {
			return m, tea.Quit
		}
		if m.screen.active() {
			return m.screenKey(msg)
		}
		if m.keyHelp {
			switch msg.String() {
			case "esc", "?":
				m.keyHelp = false
				m.updateInspector()
			case "q":
				return m, tea.Quit
			default:
				var cmd tea.Cmd
				m.inspector, cmd = m.inspector.Update(msg)
				return m, cmd
			}
			return m, nil
		}
		if m.recipient != nil {
			if m.sending {
				return m, nil
			}
			switch msg.String() {
			case "esc":
				m.recipient = nil
				m.answering = inputRequest{}
				m.draft.Reset()
				m.message = ""
				return m, nil
			case "enter":
				if strings.TrimSpace(m.draft.Value()) != "" {
					m.sending = true
					if m.answering.id != "" {
						m.message = "Submitting answer…"
						return m, m.answering.send(*m.recipient, m.draft.Value())
					}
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
				m.loadID++
				return m, m.reload()
			}
		}
		if m.view != 2 {
			if msg.String() == "@" && m.view == 0 && !m.detail {
				machines := m.machineFilters()
				m.machine = machines[(slices.Index(machines, m.machine)+1)%len(machines)]
				m.selection = 0
				m.updateInspector()
				return m, nil
			}
			if msg.String() == "b" {
				machine, ok := m.threadsHost()
				if !ok {
					m.message = "Atuin Threads is available on local and configured SSH hosts."
					return m, nil
				}
				cmd, err := threadsPicker(machine, "")
				if err != nil {
					m.message = err.Error()
					return m, nil
				}
				return m, tea.ExecProcess(cmd, centerProcessResult)
			}
			if msg.String() == "?" {
				m.keyHelp = true
				m.updateInspector()
				return m, nil
			}
			if msg.String() == "z" && m.view == 0 && !m.detail && m.search.Value() == "" {
				m.allHistory = !m.allHistory
				m.selection = min(m.selection, max(0, len(m.rows())-1))
				m.updateInspector()
				return m, nil
			}
			if msg.String() == "m" || (msg.String() == "A" && m.conversation.input.id != "") {
				if row := m.selected(); row != nil && row.canReply() {
					m.recipient = row
					if msg.String() == "A" {
						m.answering = m.conversation.input
					}
					m.message = ""
					m.draft.Reset()
					m.draft.Prompt = "› "
					m.draft.CharLimit = 0
					m.draft.Width = max(1, m.width-3)
					return m, m.draft.Focus()
				}
			}
			switch msg.String() {
			case "n":
				return m.openSessionScreen("new")
			case "H":
				if row := m.selected(); row != nil && row.SessionID != "" {
					return m.openSessionScreen("handoff")
				}
			case "enter":
				if row := m.selected(); row != nil {
					if sessionRefFor(*row) != "" {
						return m.openSessionScreen("review")
					}
					m.detail = true
					m.updateInspector()
				}
				return m, nil
			}
			if m.detail {
				switch msg.String() {
				case "esc", "h":
					m.detail = false
					m.updateInspector()
					return m, nil
				case "a", "B", "s", "f", "p", "o", "v", "g", "t":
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
			case "d":
				if m.selected() != nil {
					m.detail = true
					m.updateInspector()
				}
			case "left", "h":
				m.switchView((m.view + 2) % 3)
			case "right", "l":
				m.switchView((m.view + 1) % 3)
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
			case "a", "B", "s", "f", "p", "o", "v", "g", "t":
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

func (m center) threadsHost() (string, bool) {
	if m.missingSelection != nil && m.selection < 0 {
		return "", false
	}
	host := "local"
	if m.view == 0 && m.machine != "" {
		host = m.machine
	}
	if row := m.selected(); row != nil {
		if row.source != nil {
			return "", false
		}
		if row.Host != "" {
			host = row.Host
		}
	}
	return host, host == "local" || slices.Contains(m.machines, host)
}

func (m center) activate(key string) (tea.Model, tea.Cmd) {
	row := m.selected()
	if row == nil {
		return m, nil
	}
	c := m.data.findTask(row.TaskID)
	actions := m.actions(*row, c)
	for _, action := range actions {
		if action.key == key {
			if key == "a" || key == "s" {
				if m.opening {
					return m, nil
				}
				m.opening, m.message = true, "Opening session…"
			}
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
	for _, action := range m.actions(row, c) {
		hints = append(hints, action.key+" "+action.title)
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

func (row centerRow) attachable() bool {
	return row.Status != "offline" && row.Status != "saved" && paneAddress.MatchString(row.Address) && (row.Host == "local" || hostAlias.MatchString(row.Host))
}

func (row centerRow) isRuntime() bool { return row.source != nil && row.SessionID == "" }

func (row centerRow) hasTerminalProvider() bool {
	if row.source == nil {
		return false
	}
	_, ok := row.source.Actions["agent-center.terminal"]
	return ok
}

func (row centerRow) openTerminal(id string) tea.Cmd {
	return func() tea.Msg {
		data, err := invokeCenterProvider(*row.source, "terminal", map[string]string{"id": id})
		if err != nil {
			return centerMessage{err.Error()}
		}
		var argv centerTerminal
		if err := json.Unmarshal(data, &argv); err != nil || len(argv) == 0 || argv[0] == "" {
			return centerMessage{"Provider returned an invalid terminal command."}
		}
		return argv
	}
}

func (m center) actions(row centerRow, c *card) []centerAction {
	var actions []centerAction
	if row.canAttachSession() {
		actions = append(actions, centerAction{"a", "Attach", sessionTerminalAction(row, false)})
	}
	if row.canResumeSession() {
		actions = append(actions, centerAction{"s", "Resume", sessionTerminalAction(row, true)})
	}
	if row.hasTerminalProvider() && row.Terminal.Browse != "" {
		actions = append(actions, centerAction{"B", "Browse terminals", row.openTerminal(row.Terminal.Browse)})
	}
	if row.source != nil && row.canRead() {
		actions = append(actions, centerAction{"t", "Read transcript in Leaf", func() tea.Msg {
			output, err := invokeSessionProvider(row, "transcript", nil)
			if err != nil {
				return centerMessage{err.Error()}
			}
			var markdown string
			if err := json.Unmarshal(output, &markdown); err != nil {
				return centerMessage{err.Error()}
			}
			return centerDocument(markdown)
		}})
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
