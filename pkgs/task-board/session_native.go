package main

import (
	"cmp"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type nativeSessionIndex struct {
	Schema   string
	Errors   []string
	Sessions []struct {
		Harness, ID, Title, Cwd, Branch, Updated, Path string
	}
}

func readNativeSessions(machine string) ([]centerRow, []string) {
	return queryNativeSessions(machine)
}

var nativeScopes sync.Map

func checkoutScopedHarness(harness string) bool {
	path := filepath.Join(centerConfigHome(), "sysinit", "agents.json")
	scopes, ok := nativeScopes.Load(path)
	if !ok {
		var catalog struct {
			Agents []struct{ Name, SessionScope string }
		}
		data, err := os.ReadFile(path)
		if err != nil || json.Unmarshal(data, &catalog) != nil {
			return false
		}
		indexed := map[string]bool{}
		for _, agent := range catalog.Agents {
			indexed[agent.Name] = agent.SessionScope == "checkout"
		}
		scopes, _ = nativeScopes.LoadOrStore(path, indexed)
	}
	return scopes.(map[string]bool)[harness]
}

func resolveNativeSession(machine, harness, id, checkout string) (centerRow, error) {
	rows, failures := queryNativeSessions(machine, "--harness="+harness, "--id="+id)
	var matching []centerRow
	for _, row := range rows {
		if row.Agent == harness && row.SessionID == id && (checkout == "" || checkout == row.checkout()) {
			matching = append(matching, row)
		}
	}
	switch len(matching) {
	case 1:
		return matching[0], nil
	case 0:
		if len(failures) > 0 {
			return centerRow{}, fmt.Errorf("%s", strings.Join(failures, "; "))
		}
		return centerRow{}, fmt.Errorf("%s did not report that session on %s", harness, machine)
	default:
		return centerRow{}, fmt.Errorf("several %s sessions on %s use that ID; select a checkout-qualified reference", harness, machine)
	}
}

func queryNativeSessions(machine string, options ...string) ([]centerRow, []string) {
	index, err := readAtJSON[nativeSessionIndex](machine, "agents", append([]string{"native-index"}, options...)...)
	if err != nil {
		return nil, []string{fmt.Sprintf("%s native sessions: %v", machine, err)}
	}
	if index.Schema != "sysinit.native-sessions/v1" {
		return nil, []string{machine + " native sessions: unsupported index format"}
	}
	var rows []centerRow
	for _, s := range index.Sessions {
		if s.Harness == "" || s.ID == "" {
			continue
		}
		title := cmp.Or(strings.TrimSpace(s.Title), s.ID)
		row := centerRow{Title: title, Agent: s.Harness, SessionID: s.ID, Host: machine,
			Status: "saved", Repo: s.Cwd, Branch: s.Branch, remote: machine != "local"}
		row.ID = sessionRefFor(row)
		if updated, err := time.Parse(time.RFC3339Nano, s.Updated); err == nil {
			row.Since = updated.Unix()
		}
		if filepath.IsAbs(s.Path) {
			row.nativePath = s.Path
		}
		rows = append(rows, row)
	}
	for i, diagnostic := range index.Errors {
		index.Errors[i] = machine + ": " + diagnostic
	}
	return rows, index.Errors
}
