package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"

	tea "github.com/charmbracelet/bubbletea"
)

type exchange struct{ role, text string }

type conversation struct {
	events         []exchange
	source         string
	captureUpdated time.Time
}

func (c *conversation) add(role, value string) {
	value = strings.TrimSpace(value)
	if value == "" {
		return
	}
	if role == "You" {
		for _, prefix := range []string{"<environment_context", "<permissions instructions", "<user_instructions", "# AGENTS.md instructions for ", "<INSTRUCTIONS>", "<turn_aborted", "<subagent_notification"} {
			if strings.HasPrefix(value, prefix) {
				return
			}
		}
	}
	if chars := []rune(value); len(chars) > 8000 {
		value = string(chars[:8000]) + "…"
	}
	c.events = append(c.events, exchange{role, value})
}

var codexID = regexp.MustCompile(`^[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$`)

func codexConversation(id string) (conversation, error) {
	c := conversation{source: "Codex session file"}
	if !codexID.MatchString(id) {
		return c, errors.New("invalid Codex thread ID")
	}
	root := os.Getenv("CODEX_HOME")
	if root == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return c, err
		}
		root = filepath.Join(home, ".codex")
	}
	files, err := filepath.Glob(filepath.Join(root, "sessions", "*", "*", "*", "rollout-*-"+id+".jsonl"))
	if err != nil || len(files) != 1 {
		return c, errors.New("session file unavailable")
	}
	f, err := os.Open(files[0])
	if err != nil {
		return c, err
	}
	defer func() { _ = f.Close() }()
	info, err := f.Stat()
	if err != nil {
		return c, err
	}
	const tail = 2 << 20
	start := max(int64(0), info.Size()-tail)
	data, err := io.ReadAll(io.NewSectionReader(f, start, info.Size()-start))
	if err != nil {
		return c, err
	}
	if start > 0 {
		_, data, _ = bytes.Cut(data, []byte("\n"))
	}
	for line := range bytes.SplitSeq(data, []byte("\n")) {
		var event struct {
			Type    string
			Payload struct {
				Type, Role, Channel, Name string
				Content                   []struct{ Type, Text string }
				Arguments, Input          string
			}
		}
		if json.Unmarshal(line, &event) != nil || event.Type != "response_item" {
			continue
		}
		p := event.Payload
		switch p.Type {
		case "message":
			role := "You"
			if p.Role == "assistant" && (p.Channel == "" || p.Channel == "commentary" || p.Channel == "final") {
				role = "Agent"
			} else if p.Role != "user" {
				continue
			}
			for _, part := range p.Content {
				if part.Type == "input_text" || part.Type == "output_text" {
					c.add(role, part.Text)
				}
			}
		case "function_call", "custom_tool_call":
			var args struct{ Cmd, Title string }
			_ = json.Unmarshal([]byte(p.Arguments), &args)
			if args.Cmd == "" && p.Input != "" {
				for line := range strings.SplitSeq(p.Input, "\n") {
					line = strings.TrimSpace(line)
					if line != "" && !strings.HasPrefix(line, "// @exec:") {
						args.Cmd = line
						break
					}
				}
			}
			c.add("Tool", toolLabel(p.Name, args.Cmd, args.Title))
		}
	}
	return c, nil
}

func toolLabel(name, command, title string) string {
	if title != "" {
		return title
	}
	if command != "" {
		return name + "  " + command
	}
	return name
}

func capturedConversation(row centerRow) (conversation, error) {
	c := conversation{source: "Atuin capture"}
	id := row.capture
	if id == "" {
		id = row.SessionID
	}
	command, args := "atuin", []string{"threads", "show", "--style", "json", "--", id}
	if row.remote {
		// Reduce the transcript on its owner before sending it over SSH.
		const recent = `atuin threads show --style json -- "$1" | jq -c '{
  session,
  messages: ([.messages[]
    | select(.role == "user" or .role == "assistant")
    | {role, content: [.content[]?
        | select(.type == "text" or .type == "tool_call")
        | {type, name, text: ((.text // "")[:8000])}]}
    | select(.content | length > 0)][-64:])
}'`
		command, args = "sh", []string{"-c", recent, "sh", id}
	}
	thread, err := readAtJSON[struct {
		Session  capturedThread
		Messages []struct {
			Role    string
			Content []struct{ Type, Text, Name string }
		}
	}](row.Host, command, args...)
	if err != nil {
		return c, err
	}
	if centerThreadKey(row.Agent, row.SessionID) != [2]string{thread.Session.Harness, thread.Session.ID} {
		return c, errors.New("capture belongs to another session")
	}
	c.captureUpdated = thread.Session.Updated
	for _, message := range thread.Messages {
		for _, part := range message.Content {
			switch {
			case message.Role == "user" && part.Type == "text":
				c.add("You", part.Text)
			case message.Role == "assistant" && part.Type == "text":
				c.add("Agent", part.Text)
			case message.Role == "assistant" && part.Type == "tool_call":
				c.add("Tool", part.Name)
			}
		}
	}
	return c, nil
}

func openCodeConversation(machine, id string) (conversation, error) {
	c := conversation{source: "OpenCode session"}
	page, err := readAtJSON[struct {
		Data []struct {
			Type, Text string
			Content    []struct {
				Type, Text, Name string
				State            struct{ Input json.RawMessage }
			}
		}
	}](machine, "opencode", "api", "session.message.list", "--param", "sessionID="+id, "--param", "order=desc", "--param", "limit=24")
	if err != nil {
		return c, err
	}
	for _, m := range slices.Backward(page.Data) {
		switch m.Type {
		case "user":
			c.add("You", m.Text)
		case "assistant":
			for _, p := range m.Content {
				switch p.Type {
				case "text":
					c.add("Agent", p.Text)
				case "tool":
					var args struct{ Command, Description string }
					_ = json.Unmarshal(p.State.Input, &args)
					c.add("Tool", toolLabel(p.Name, args.Command, args.Description))
				}
			}
		}
	}
	return c, nil
}

func (r centerRow) canRead() bool {
	if r.source != nil {
		_, ok := r.source.Actions["agent-center.transcript"]
		return ok && r.SessionID != "" && r.Status != "offline"
	}
	return (r.Host == "local" || r.remote) && (r.SessionID != "" || paneAddress.MatchString(r.Address))
}

func readConversation(row centerRow, previous conversation) (conversation, error) {
	if !row.canRead() {
		return conversation{}, errors.New("no session linked on this machine")
	}
	if row.source != nil {
		c := conversation{source: row.source.Name}
		output, err := centerProviderAction(*row.source, "transcript", row.SessionID)
		if err != nil {
			return c, err
		}
		var markdown string
		if err = json.Unmarshal(output, &markdown); err != nil {
			return c, err
		}
		c.add("Transcript", markdown)
		return c, nil
	}
	if row.SessionID != "" {
		var c conversation
		var err error
		switch row.Agent {
		case "codex":
			if !row.remote {
				c, err = codexConversation(row.SessionID)
			}
		case "opencode":
			c, err = openCodeConversation(row.Host, row.SessionID)
		}
		if err == nil && c.source != "" {
			return c, nil
		}
		if !previous.captureUpdated.IsZero() {
			threads, listErr := readAtJSON[[]capturedThread](row.Host, "atuin", "threads", "list", "--style", "json")
			if listErr == nil {
				for _, thread := range threads {
					if thread.Capture == row.capture && previous.captureUpdated.Equal(thread.Updated) {
						return previous, nil
					}
				}
			}
		}
		c, err = capturedConversation(row)
		if err == nil && len(c.events) > 0 {
			return c, nil
		}
		if !paneAddress.MatchString(row.Address) {
			if err == nil {
				err = errors.New("no recorded conversation")
			}
			return c, err
		}
	}
	name, args := "ty", []string{"pane", "read", row.Address}
	if row.remote {
		name, args = "sh", []string{"-c", `export WEZTERM_UNIX_SOCKET="$HOME/.local/state/wezterm/mux.sock"; exec ty pane read "$1"`, "sh", row.Address}
	}
	data, _, err := runAt(row.Host, name, args...)
	c := conversation{source: "WezTerm pane"}
	if err == nil {
		lines := strings.Split(strings.TrimSpace(string(data)), "\n")
		c.add("Terminal", strings.Join(lines[max(0, len(lines)-14):], "\n"))
	}
	return c, err
}

func (r centerRow) canReply() bool {
	if r.SessionID == "" || r.Status == "offline" {
		return false
	}
	if r.source != nil {
		_, ok := r.source.Actions["agent-center.send"]
		return ok
	}
	return (r.Host == "local" || r.remote) && ((r.Agent == "codex" && codexID.MatchString(r.SessionID)) || r.Agent == "opencode")
}

type replyResult struct{ err error }

func sendReply(row centerRow, message string) tea.Cmd {
	return func() tea.Msg {
		if !row.canReply() || strings.TrimSpace(message) == "" {
			return replyResult{errors.New("missing reply or session target")}
		}
		var err error
		switch {
		case row.source != nil:
			_, err = invokeCenterProvider(*row.source, "send", map[string]string{"session_id": row.SessionID, "text": message})
		case row.Agent == "codex":
			_, _, err = runAt(row.Host, "codex", "queue", "--thread", row.SessionID, "--message="+message)
		case row.Agent == "opencode":
			body, _ := json.Marshal(map[string]string{"text": message, "delivery": "queue"})
			type acknowledgement struct{ Data struct{ SessionID string } }
			var ack acknowledgement
			ack, err = readAtJSON[acknowledgement](row.Host, "opencode", "api", "session.prompt", "--param", "sessionID="+row.SessionID, "--data", string(body))
			if err == nil && ack.Data.SessionID != row.SessionID {
				err = fmt.Errorf("OpenCode did not acknowledge session %s", row.SessionID)
			}
		}
		return replyResult{err}
	}
}
