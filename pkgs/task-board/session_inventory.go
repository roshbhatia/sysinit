package main

import (
	"cmp"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

// References name the store that owns an ID. A pane is a temporary fallback
// for a live agent that hasn't reported a conversation ID.
func sessionRefFor(row centerRow) string {
	if row.Host == "" || row.Agent == "" {
		return ""
	}
	var parts []string
	scoped := row.source == nil && checkoutScopedHarness(row.Agent)
	switch {
	case row.source != nil && row.SessionID != "":
		parts = []string{"provider", row.source.Name, row.Host, row.Agent, row.SessionID}
	case row.source != nil:
		return ""
	case row.SessionID != "" && (!scoped || filepath.IsAbs(row.checkout())):
		parts = []string{"session", row.Host, row.Agent, row.SessionID}
		if scoped {
			parts = append(parts, filepath.Clean(row.checkout()))
		}
	default:
		return ""
	}
	for i := range parts {
		parts[i] = url.PathEscape(parts[i])
	}
	return strings.Join(parts, "/")
}

// Parse before any discovery so an untrusted reference cannot select an SSH host.
func parseSessionRef(ref string) ([]string, error) {
	parts := strings.Split(ref, "/")
	for i, part := range parts {
		v, err := url.PathUnescape(part)
		if err != nil || v == "" || url.PathEscape(v) != part {
			return nil, fmt.Errorf("invalid session reference %q", ref)
		}
		parts[i] = v
	}
	switch parts[0] {
	case "session":
		if len(parts) == 4 && !checkoutScopedHarness(parts[2]) {
			return parts, nil
		}
		if len(parts) == 5 && checkoutScopedHarness(parts[2]) && filepath.IsAbs(parts[4]) && filepath.Clean(parts[4]) == parts[4] {
			return parts, nil
		}
	case "provider":
		if len(parts) == 5 {
			return parts, nil
		}
	}
	return nil, fmt.Errorf("invalid session reference %q; copy a reference from agents status", ref)
}

func resolveSessionRef(ref string) (centerRow, error) {
	parts, err := parseSessionRef(ref)
	if err != nil {
		return centerRow{}, err
	}
	var rows []centerRow
	var diagnostics []string
	switch parts[0] {
	case "session":
		host := parts[1]
		if !configuredSessionHost(host) {
			return centerRow{}, fmt.Errorf("session host %q is not configured", host)
		}
		checkout := ""
		if len(parts) == 5 {
			checkout = parts[4]
		}
		// Resolve only the named harness. Starting every native index to open a
		// known conversation makes a slow, unrelated installation delay Review.
		rows, diagnostics = readSessionSources(func() ([]centerRow, []string) { return discoverMachineActivity(host) }, func() ([]centerRow, []string) {
			native, err := resolveNativeSession(host, parts[2], parts[3], checkout)
			if err != nil {
				return nil, []string{err.Error()}
			}
			return []centerRow{native}, nil
		})
		rows = mergeSessionRows(rows)
	case "provider":
		if parts[1] != hostedStore.Name {
			return centerRow{}, fmt.Errorf("session provider %q is unavailable", parts[1])
		}
		rows, diagnostics = hostedSessions()
	}
	for _, row := range rows {
		if sessionRefFor(row) == ref {
			return row, nil
		}
	}
	if len(diagnostics) > 0 {
		return centerRow{}, fmt.Errorf("session %q unavailable (%s)", ref, strings.Join(diagnostics, "; "))
	}
	return centerRow{}, fmt.Errorf("session %q is no longer in the owner's inventory", ref)
}

func readSessionSources(reads ...func() ([]centerRow, []string)) ([]centerRow, []string) {
	type result struct {
		rows        []centerRow
		diagnostics []string
	}
	results := make([]result, len(reads))
	var group sync.WaitGroup
	for i, read := range reads {
		group.Go(func() { results[i].rows, results[i].diagnostics = read() })
	}
	group.Wait()
	var rows []centerRow
	var diagnostics []string
	for _, result := range results {
		rows = append(rows, result.rows...)
		diagnostics = append(diagnostics, result.diagnostics...)
	}
	return rows, diagnostics
}

func discoverMachineActivity(machine string) ([]centerRow, []string) {
	home, _ := os.UserHomeDir()
	rows, diagnostics := readSessionSources(func() ([]centerRow, []string) {
		threads, err := readAtJSON[[]capturedThread](machine, "atuin", "threads", "list", "--this-host", "--style", "json")
		if err != nil {
			return nil, []string{machine + " captured conversations: " + err.Error()}
		}
		// Atuin includes pre-host-ID records with --this-host. All returned rows
		// belong to this store. Its list is newest first when a native ID recurs.
		for i := range threads {
			threads[i].Host = machine
		}
		return addCapturedThreads(nil, threads, machine, home, machine), nil
	})
	for _, saved := range savedHandoffRows() {
		if saved.Host == machine && saved.source == nil {
			rows = append(rows, saved)
		}
	}
	return mergeSessionRows(rows), diagnostics
}

func mergeSessionRows(rows []centerRow) []centerRow {
	positions := map[string]int{}
	result := make([]centerRow, 0, len(rows))
	for _, row := range rows {
		ref := sessionRefFor(row)
		if ref == "" {
			result = append(result, row)
			continue
		}
		if row.ID == "" {
			row.ID = ref
		}
		i, ok := positions[ref]
		if !ok {
			positions[ref] = len(result)
			result = append(result, row)
			continue
		}
		result[i] = mergeSessionEvidence(result[i], row)
	}
	home, _ := os.UserHomeDir()
	for i := range result {
		row := &result[i]
		if row.Area == "" {
			row.Area = "unclassified"
			if row.Host == "local" && row.source == nil {
				row.Area = (task{Repo: row.checkout()}).area(home)
			}
		}
	}
	return result
}

func mergeSessionEvidence(a, b centerRow) centerRow {
	// Keep the live owner's status and attachment. For saved copies, prefer
	// the latest title and checkout, then fill missing evidence from the other.
	aLive, bLive := a.Status != "saved", b.Status != "saved"
	if (!aLive && bLive) || (aLive == bLive && b.Since > a.Since) {
		a, b = b, a
	}
	a.Title = cmp.Or(a.Title, b.Title)
	a.TaskID = cmp.Or(a.TaskID, b.TaskID)
	a.Repo = cmp.Or(a.Repo, b.Repo)
	a.Worktree = cmp.Or(a.Worktree, b.Worktree)
	a.Branch = cmp.Or(a.Branch, b.Branch)
	a.Area = cmp.Or(a.Area, b.Area)
	a.nativePath = cmp.Or(a.nativePath, b.nativePath)
	a.Review = cmp.Or(a.Review, b.Review)
	a.capture = cmp.Or(a.capture, b.capture)
	return a
}
