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
	"sync"
	"time"

	tea "github.com/charmbracelet/bubbletea"
)

type exchange struct{ role, text string }

type observedMessage struct {
	id, text string
	at       time.Time
}

type inputRequest struct {
	kind, id, field, hint string
}

func (r inputRequest) send(row centerRow, value string) tea.Cmd {
	return func() tea.Msg {
		var body []byte
		var param, operation string
		switch r.kind {
		case "permission":
			if value != "once" && value != "reject" {
				return replyResult{err: errors.New("enter once to allow this request or reject to deny it")}
			}
			param, operation = "requestID=", "session.permission.reply"
			body, _ = json.Marshal(map[string]string{"decision": value})
		case "form":
			param, operation = "formID=", "session.form.reply"
			var answer map[string]any
			if r.field != "" {
				answer = map[string]any{r.field: value}
			} else if json.Unmarshal([]byte(value), &answer) != nil || answer == nil {
				return replyResult{err: errors.New("enter a JSON object with the form field names")}
			}
			body, _ = json.Marshal(map[string]any{"answer": answer})
		default:
			return replyResult{err: errors.New("no pending request")}
		}
		_, _, err := runAt(row.Host, "opencode", "api", operation, "--param", "sessionID="+row.SessionID, "--param", param+r.id, "--data", string(body))
		return replyResult{err: err}
	}
}

type conversation struct {
	input          inputRequest
	status, reason string
	statusAt       time.Time
	messages       []observedMessage
	events         []exchange
	source         string
	captureUpdated time.Time
	captureDir     string
	turn           reviewChanges
	tests          []reviewTest
	nativeID       string
	turnID         string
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

func codexConversation(machine, id string) (conversation, error) {
	c := conversation{source: "Codex session file", nativeID: id}
	if !codexID.MatchString(id) {
		return c, errors.New("invalid Codex thread ID")
	}
	if machine != "local" {
		const recent = `set -- "${CODEX_HOME:-$HOME/.codex}"/sessions/*/*/*/rollout-*-"$1".jsonl
[ "$#" = 1 ] && [ -f "$1" ] && tail -c 2097152 "$1"`
		data, _, err := runAt(machine, "sh", "-c", recent, "sh", id)
		if err == nil {
			c.readCodex(data)
		}
		return c, err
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
	c.readCodex(data)
	return c, nil
}

func (c *conversation) readCodex(data []byte) {
	var questionID string
	for line := range bytes.SplitSeq(data, []byte("\n")) {
		var event struct {
			Type      string
			Timestamp time.Time
			Payload   struct {
				Type, Role, Channel, Name, Recipient string
				Content                              []struct{ Type, Text string }
				Arguments, Input, Message            string
				CallID                               string `json:"call_id"`
				UnifiedDiff                          string `json:"unified_diff"`
				ThreadID                             string `json:"thread_id"`
				TurnID                               string `json:"turn_id"`
				Item                                 json.RawMessage
			}
		}
		if json.Unmarshal(line, &event) != nil {
			continue
		}
		p := event.Payload
		if event.Type == "event_msg" {
			if p.ThreadID != "" && c.nativeID != "" && p.ThreadID != c.nativeID {
				continue
			}
			if p.Type != "task_started" && p.TurnID != "" && c.turnID != "" && p.TurnID != c.turnID {
				continue
			}
			switch p.Type {
			case "task_started":
				c.turnID = p.TurnID
				c.turn, c.tests = reviewChanges{}, nil
				c.statusAt = event.Timestamp
				c.status, c.reason, questionID = "working", "", ""
			case "task_complete":
				c.status, c.reason, questionID = "done", "", ""
			case "turn_aborted":
				c.status, c.reason, questionID = "interrupted", "", ""
			case "error":
				c.status, c.reason = "failed", p.Message
			case "turn_diff":
				c.turn.Source, c.turn.Diff, c.turn.Truncated = "Codex turn diff", p.UnifiedDiff, false
			case "item_completed":
				c.readCodexReviewItem(p.Item)
			}
			continue
		}
		if event.Type != "response_item" {
			continue
		}
		switch p.Type {
		case "message":
			role := "You"
			if p.Role == "assistant" && (p.Recipient == "" || p.Recipient == "all") && (p.Channel == "" || p.Channel == "commentary" || p.Channel == "final") {
				role = "Agent"
			} else if p.Role != "user" {
				continue
			}
			for _, part := range p.Content {
				if part.Type == "input_text" || part.Type == "output_text" {
					c.add(role, part.Text)
					if role == "You" && part.Type == "input_text" {
						c.messages = append(c.messages, observedMessage{text: part.Text, at: event.Timestamp})
					}
				}
			}
		case "function_call", "custom_tool_call":
			var args struct {
				Cmd, Title string
				Questions  []struct{ Question string }
			}
			_ = json.Unmarshal([]byte(p.Arguments), &args)
			if (p.Name == "request_user_input" || p.Name == "functions.request_user_input") && len(args.Questions) > 0 {
				c.statusAt = event.Timestamp
				c.status, c.reason, questionID = "waiting", args.Questions[0].Question, p.CallID
			}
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
		case "function_call_output":
			if questionID != "" && questionID == p.CallID {
				c.statusAt = event.Timestamp
				c.status, c.reason, questionID = "working", "", ""
			}
		}
	}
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
		return c, errors.New("no capture linked to this conversation on " + row.Host)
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
	if checkoutScopedHarness(row.Agent) && (!filepath.IsAbs(thread.Session.Directory) || filepath.Clean(thread.Session.Directory) != filepath.Clean(row.checkout())) {
		return c, errors.New("capture belongs to another checkout")
	}
	if thread.Session.Capture != "" && row.capture != thread.Session.Capture {
		return c, errors.New("another capture was returned for this session")
	}
	c.captureUpdated = thread.Session.Updated
	c.captureDir = thread.Session.Directory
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
			ID, Type, Text, Outcome string
			Error                   struct{ Message string }
			Content                 []struct {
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
			c.messages = append(c.messages, observedMessage{id: m.ID, text: m.Text})
			c.status, c.reason = "", ""
		case "idle":
			switch m.Outcome {
			case "succeeded":
				c.status = "done"
			case "failed":
				c.status, c.reason = "failed", m.Error.Message
			case "interrupted":
				c.status = "interrupted"
			}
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
	// These snapshots include requests that predate opening the center.
	var group sync.WaitGroup
	var active bool
	var question, permission string
	var formRequest, permissionRequest inputRequest
	var activeErr, questionErr, permissionErr error
	group.Go(func() {
		result, err := readAtJSON[struct {
			Data map[string]struct{ Type string }
		}](machine, "opencode", "api", "session.active")
		active, activeErr = result.Data[id].Type == "running", err
	})
	group.Go(func() {
		result, err := readAtJSON[struct {
			Data []struct {
				ID, SessionID, Title string
				Fields               []struct {
					Title, Key, Type string
					Hidden           bool
					Options          []struct{ Value string }
				}
			}
		}](machine, "opencode", "api", "session.form.list", "--param", "sessionID="+id)
		questionErr = err
		for _, form := range result.Data {
			if form.SessionID == id {
				question = form.Title
				var fields []string
				external := false
				for _, f := range form.Fields {
					if f.Hidden {
						continue
					}
					if f.Type == "external" {
						external = true
					}
					fields = append(fields, f.Key+" ("+f.Type+")")
					if f.Title != "" && f.Title != question {
						question = strings.TrimSpace(question + "  " + f.Title)
					}
					var options []string
					for _, option := range f.Options {
						options = append(options, option.Value)
					}
					if len(options) > 0 {
						question += " (" + strings.Join(options, ", ") + ")"
					}
				}
				if form.ID != "" && !external {
					formRequest = inputRequest{kind: "form", id: form.ID, hint: "JSON answers for " + strings.Join(fields, ", ")}
					if len(form.Fields) == 1 && form.Fields[0].Type == "string" {
						formRequest.field, formRequest.hint = form.Fields[0].Key, "Enter your answer"
					}
				}
				if question == "" {
					question = "Answer the pending form"
				}
				break
			}
		}
	})
	group.Go(func() {
		result, err := readAtJSON[struct {
			Data []struct {
				ID, SessionID, Message, Action string
				Resources                      []string
			}
		}](machine, "opencode", "api", "session.permission.list", "--param", "sessionID="+id)
		permissionErr = err
		for _, p := range result.Data {
			if p.SessionID == id {
				permission = p.Message
				if p.ID != "" {
					permissionRequest = inputRequest{kind: "permission", id: p.ID, hint: "Type once to allow this request or reject to deny it"}
				}
				if permission == "" {
					permission = strings.TrimSpace("Allow "+p.Action+" "+strings.Join(p.Resources, ", ")) + "?"
				}
				break
			}
		}
	})
	group.Wait()
	switch {
	case permission != "":
		c.status, c.reason, c.input = "waiting", permission, permissionRequest
	case question != "":
		c.status, c.reason, c.input = "waiting", question, formRequest
	case activeErr != nil || questionErr != nil || permissionErr != nil:
		c.status, c.reason = "unknown", "Live session state unavailable"
	case active:
		c.status, c.reason = "working", ""
	case c.status == "":
		c.status = "unknown"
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

func readNativeConversation(row centerRow) (conversation, error) {
	var c conversation
	var err error
	switch row.Agent {
	case "codex":
		c, err = codexConversation(row.Host, row.SessionID)
		if c.status == "working" && row.Status == "waiting" && row.Since > 0 && row.Since >= c.statusAt.Unix() {
			c.status, c.reason = row.Status, row.Reason
		}
	case "opencode":
		c, err = openCodeConversation(row.Host, row.SessionID)
	case "claude":
		c, err = claudeConversation(row.Host, row.SessionID)
	case "pi":
		c, err = piConversation(row)
	case "goose":
		c, err = gooseHandoffConversation(row)
	}
	return c, err
}

func visibleConversationText(event exchange) bool {
	switch event.role {
	case "You", "Agent", "Transcript", "Terminal":
		return true
	}
	return false
}

func readLinkedCapture(row centerRow, previous conversation) (conversation, error) {
	if row.capture != "" && !previous.captureUpdated.IsZero() {
		threads, err := readAtJSON[[]capturedThread](row.Host, "atuin", "threads", "list", "--this-host", "--style", "json")
		if err == nil {
			for _, thread := range threads {
				if thread.Capture == row.capture && previous.captureUpdated.Equal(thread.Updated) {
					return previous, nil
				}
			}
		}
	}
	return capturedConversation(row)
}

func readConversation(row centerRow, previous conversation) (conversation, error) {
	if !row.canRead() {
		return conversation{}, errors.New("no session linked on this machine")
	}
	if row.source != nil {
		c := conversation{source: row.source.Name}
		output, err := invokeSessionProvider(row, "transcript", nil)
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
		c, err := readNativeConversation(row)
		nativeAvailable := err == nil && c.source != ""
		if nativeAvailable && slices.ContainsFunc(c.events, visibleConversationText) {
			return c, nil
		}
		captured, captureErr := readLinkedCapture(row, previous)
		if captureErr == nil && slices.ContainsFunc(captured.events, visibleConversationText) {
			if !nativeAvailable {
				return captured, nil
			}
			// Keep native turn, test and approval evidence when the visible transcript
			// was only recorded by the owner's capture service.
			var visible []exchange
			for _, event := range captured.events {
				if visibleConversationText(event) {
					visible = append(visible, event)
				}
			}
			c.events = append(visible, c.events...)
			c.source, c.captureUpdated = captured.source, captured.captureUpdated
			return c, nil
		}
		if nativeAvailable {
			return c, nil
		}
		if !paneAddress.MatchString(row.Address) {
			if row.capture != "" {
				if captureErr != nil {
					return captured, captureErr
				}
				return captured, errors.New("no visible messages in the linked capture")
			}
			if err != nil {
				return c, err
			}
			return c, captureErr
		}
	}
	data, _, err := runCommand("agents", sessionPaneArgs(row, "--read")...)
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

type replyResult struct {
	err       error
	messageID string
	submitted time.Time
}

func sendReply(row centerRow, message string) tea.Cmd {
	return func() tea.Msg {
		if !row.canReply() || strings.TrimSpace(message) == "" {
			return replyResult{err: errors.New("missing reply or session target")}
		}
		result := replyResult{submitted: time.Now()}
		var err error
		switch {
		case row.source != nil:
			_, err = invokeSessionProvider(row, "send", map[string]string{"text": message})
		case row.Agent == "codex":
			_, _, err = runAt(row.Host, "codex", "queue", "--thread", row.SessionID, "--message="+message)
		case row.Agent == "opencode":
			body, _ := json.Marshal(map[string]string{"text": message, "delivery": "queue"})
			type acknowledgement struct {
				Data struct{ SessionID, ID string }
			}
			var ack acknowledgement
			ack, err = readAtJSON[acknowledgement](row.Host, "opencode", "api", "session.prompt", "--param", "sessionID="+row.SessionID, "--data", string(body))
			result.messageID = ack.Data.ID
			if err == nil && ack.Data.SessionID != row.SessionID {
				err = fmt.Errorf("OpenCode did not acknowledge session %s", row.SessionID)
			}
		}
		result.err = err
		return result
	}
}
