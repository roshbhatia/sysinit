package main

import (
	"slices"
	"strings"

	tea "github.com/charmbracelet/bubbletea"
)

// Keep each source's last snapshot during a refresh. A slow SSH host or provider
// can finish later without replacing faster local results or moving the cursor.
type sessionSourceLoaded struct {
	id          uint64
	source      string
	rows        []centerRow
	diagnostics []string
	board       board
	origin      centerOrigin
}

func (m center) reload() tea.Cmd {
	cmds := []tea.Cmd{
		func() tea.Msg {
			result, err := m.board.filters.collect()
			msg := sessionSourceLoaded{id: m.loadID, source: "tasks", board: result, diagnostics: slices.Clone(result.Errors)}
			if err != nil {
				msg.diagnostics = append(msg.diagnostics, "Tasks: "+err.Error())
			}
			return msg
		},
		func() tea.Msg {
			origin, err := readCenterOrigin(m.origin)
			msg := sessionSourceLoaded{id: m.loadID, source: "origin", origin: origin}
			if err != nil {
				msg.diagnostics = []string{"Origin pane: " + err.Error()}
			}
			return msg
		},
		func() tea.Msg {
			rows, errors := discoverProviderSessions("")
			return sessionSourceLoaded{id: m.loadID, source: "providers", rows: rows, diagnostics: errors}
		},
	}
	for _, host := range append([]string{"local"}, m.machines...) {
		cmds = append(cmds, func() tea.Msg {
			rows, errors := discoverMachineActivity(host)
			return sessionSourceLoaded{id: m.loadID, source: host + "/activity", rows: rows, diagnostics: errors}
		}, func() tea.Msg {
			rows, errors := readNativeSessions(host)
			return sessionSourceLoaded{id: m.loadID, source: host + "/native", rows: rows, diagnostics: errors}
		})
	}
	return tea.Batch(cmds...)
}

func (m center) acceptSessionSource(msg sessionSourceLoaded) (tea.Model, tea.Cmd) {
	if msg.id != m.loadID {
		return m, nil
	}
	selected := m.missingSelection
	if selected == nil {
		selected = m.selected()
	}
	m.loads[msg.source] = msg
	if msg.source == "origin" {
		m.data.origin = msg.origin
	}
	if msg.source == "tasks" {
		m.setBoard(msg.board)
	}
	order := []string{"local/activity", "local/native", "providers", "tasks", "origin"}
	for _, machine := range m.machines {
		order = append(order, machine+"/activity", machine+"/native")
	}
	m.loading = false
	var rows []centerRow
	m.data.errors = nil
	for _, name := range order {
		snapshot, ok := m.loads[name]
		if !ok || snapshot.id != m.loadID {
			m.loading = true
		}
		rows = append(rows, snapshot.rows...)
		m.data.errors = append(m.data.errors, snapshot.diagnostics...)
	}
	m.data.rows = mergeSessionRows(rows)
	for i := range m.data.rows {
		row := &m.data.rows[i]
		if c := m.data.findTask(row.TaskID); c != nil {
			row.Area = c.Area
			if row.saved != "" {
				row.Title = c.Task.Description
			}
		}
	}
	m.selection = 0
	if selected != nil && m.selectionTouched {
		if m.selectRow(*selected) {
			m.missingSelection = nil
		} else {
			// Activity may drop a closed pane before the native index returns
			// its saved conversation. No other row owns the user's next action.
			m.selection, m.missingSelection, m.detail = -1, selected, false
		}
	}
	if !m.screen.active() {
		m.updateInspector()
	}
	return m, nil
}

func (m *center) selectRow(target centerRow) bool {
	matches := func(r centerRow) bool { return sameCenterSelection(r, target) }
	if index := slices.IndexFunc(m.rows(), matches); index >= 0 {
		m.selection = index
		return true
	}
	// A late host can add enough newer sessions to push the current one out
	// of the recent history. Expand the list before accepting the next key.
	if m.view == 0 && !m.allHistory {
		if index := slices.IndexFunc(m.matchingRows(), matches); index >= 0 {
			m.allHistory, m.selection = true, index
			return true
		}
	}
	return false
}

func (m center) machineFilters() []string {
	machines := append([]string{"", "local"}, m.machines...)
	for _, row := range m.data.rows {
		if row.source != nil && strings.TrimSpace(row.Host) != "" && !slices.Contains(machines, row.Host) {
			machines = append(machines, row.Host)
		}
	}
	return machines
}

func sameCenterSelection(a, b centerRow) bool {
	if a.Host != b.Host {
		return false
	}
	if a.SessionID != "" && b.SessionID != "" {
		return a.sessionKey() == b.sessionKey()
	}
	return a.ID != "" && a.ID == b.ID
}
