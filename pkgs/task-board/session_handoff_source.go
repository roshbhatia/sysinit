package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
)

// Resolve and review a transferable conversation on its owning machine. The
// controller receives the reviewed fields only after the source checks its own
// repository policy and binds the native session or capture to a worktree.
type handoffSourceRequest struct {
	Operation string `json:"operation"`
	Harness   string `json:"harness"`
	ID        string `json:"session_id"`
	Checkout  string `json:"checkout,omitempty"`
	Capture   string `json:"capture,omitempty"`
	Scope     string `json:"scope,omitempty"`
}

func handoffSourceRef(ref, target string) (centerRow, error) {
	parts, err := parseSessionRef(ref)
	if err != nil {
		return centerRow{}, err
	}
	if parts[0] == "session" && (parts[1] != "local" || target != "local") {
		if !configuredSessionHost(parts[1]) {
			return centerRow{}, fmt.Errorf("unknown source host %q", parts[1])
		}
		row := centerRow{Host: parts[1], Agent: parts[2], SessionID: parts[3]}
		if len(parts) == 5 {
			row.Repo = parts[4]
		}
		return row, nil
	}
	location := parts[1]
	if parts[0] == "provider" {
		location = parts[2]
	}
	if parts[0] != "session" && (location != "local" || target != "local") {
		return centerRow{}, errors.New("cross-host handoff requires a native conversation or an identified capture")
	}
	return resolveSessionRef(ref)
}

func transferableSource(row centerRow) (sessionHandoff, error) {
	if row.Area == "work" || row.source != nil || row.SessionID == "" || !configuredSessionHost(row.Host) {
		return sessionHandoff{}, errors.New("cross-host handoff requires an identified personal session on a configured source")
	}
	p := handoffSourceRequest{Operation: "preview-source", Harness: row.Agent, ID: row.SessionID, Checkout: row.checkout(), Capture: row.capture}
	if checkoutScopedHarness(p.Harness) {
		p.Scope = p.Checkout
	}
	if row.Host == "local" {
		return reviewTransferableSource(p)
	}
	var h sessionHandoff
	request, _ := json.Marshal(p)
	out, _, err := runWithInput(string(request), "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3", "--", row.Host, "task-board --receive-session-handoff")
	if err != nil {
		return h, fmt.Errorf("source ownership check on %s: %w", row.Host, err)
	}
	if err := json.Unmarshal(out, &h); err != nil {
		return h, err
	}
	if h.SourceMachine == "" || h.Repository == "" || h.Checkout == "" {
		return sessionHandoff{}, errors.New("source did not confirm the session owner and repository")
	}
	return h, nil
}

func handoffWorktree(path string) (string, error) {
	if !filepath.IsAbs(path) {
		return "", errors.New("missing absolute checkout")
	}
	out, _, err := runCommand("git", "-C", path, "rev-parse", "--show-toplevel")
	if err != nil {
		return "", err
	}
	return filepath.EvalSymlinks(strings.TrimSpace(string(out)))
}

func reviewTransferableSource(p handoffSourceRequest) (sessionHandoff, error) {
	var h sessionHandoff
	if p.ID == "" || p.Harness == "" {
		return h, errors.New("missing source harness or session ID")
	}
	var selectedRoot string
	if p.Checkout != "" {
		root, err := handoffWorktree(p.Checkout)
		if err != nil {
			return h, err
		}
		if _, _, err := handoffPersonalRepository(centerRow{Host: "local", Repo: root}); err != nil {
			return h, err
		}
		selectedRoot = root
	}
	owner, err := resolveNativeSession("local", p.Harness, p.ID, p.Scope)
	native := err == nil
	if !native {
		owner, err = handoffCapture(p, selectedRoot)
		if err != nil {
			return h, err
		}
	}
	root, err := handoffWorktree(owner.checkout())
	if err != nil || (selectedRoot != "" && root != selectedRoot) {
		return h, errors.New("session evidence belongs to a different or unavailable worktree")
	}
	h.Repository, h.Checkout, err = handoffPersonalRepository(owner)
	if err != nil {
		return h, err
	}
	h.SourceCheckout = owner.checkout()
	h.SourceMachine, err = os.Hostname()
	if err != nil {
		return h, err
	}
	r, err := reviewSessionWith(owner, func(r centerRow) (conversation, error) {
		if !native {
			return readTransferableCapture(r, root)
		}
		c, err := readNativeConversation(r)
		if err == nil && slices.ContainsFunc(c.events, visibleConversationText) {
			return c, nil
		}
		captured, captureErr := handoffCapture(p, root)
		if captureErr == nil {
			return readTransferableCapture(captured, root)
		}
		if err == nil {
			err = errors.New("no visible conversation in the verified source")
		}
		return c, err
	})
	if err != nil {
		return h, err
	}
	h.addReview(r)
	return h, nil
}

func readTransferableCapture(row centerRow, root string) (conversation, error) {
	c, err := capturedConversation(row)
	if err != nil {
		return conversation{}, err
	}
	dir, err := handoffWorktree(c.captureDir)
	if err != nil || dir != root {
		return conversation{}, errors.New("capture contents belong to another or unavailable worktree")
	}
	return c, nil
}

func handoffCapture(p handoffSourceRequest, root string) (centerRow, error) {
	threads, err := readJSON[[]capturedThread]("atuin", "threads", "list", "--this-host", "--style", "json")
	if err != nil {
		return centerRow{}, errors.New("source could not verify a native session or host-owned capture")
	}
	var owner centerRow
	for _, t := range threads {
		if t.ID != p.ID || t.Harness != capturedHarness(p.Harness) || !captureID.MatchString(t.Capture) || (p.Capture != "" && t.Capture != p.Capture) {
			continue
		}
		dir, err := handoffWorktree(t.Directory)
		if err != nil || (root != "" && dir != root) {
			continue
		}
		if owner.capture != "" {
			if owner.Repo != dir {
				return centerRow{}, errors.New("captures with this session ID belong to different worktrees")
			}
			continue // Atuin returns the most recent capture first.
		}
		owner = centerRow{Host: "local", Agent: p.Harness, SessionID: p.ID, Repo: dir, capture: t.Capture, Status: "saved"}
	}
	if owner.capture == "" {
		return owner, errors.New("source could not verify a native session or host-owned capture in this worktree")
	}
	return owner, nil
}
