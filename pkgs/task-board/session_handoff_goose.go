package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
)

var gooseImportedID = regexp.MustCompile(`(?m)^Session imported:\r?\n([A-Za-z0-9_][A-Za-z0-9_.-]*) - `)
var gooseNativeID = regexp.MustCompile(`^[A-Za-z0-9_][A-Za-z0-9_.-]*$`)

// Goose's importer recognizes Claude Code JSONL. Project the reviewed exchanges
// into that format so the imported conversation contains exactly the shown text.
func importHandoffGoose(packet, checkout, source string, messages []reviewMessage) (string, error) {
	if _, err := exec.LookPath("goose"); err != nil {
		return "", err
	}
	marker := filepath.Join(packet, "goose-import")
	f, err := os.OpenFile(marker, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if errors.Is(err, os.ErrExist) {
		b, e := os.ReadFile(marker)
		if e != nil {
			return "", e
		}
		id := strings.TrimSpace(string(b))
		if gooseNativeID.MatchString(id) {
			return id, nil
		}
		return "", fmt.Errorf("an import has already started for %s; inspect goose session list before retrying this packet", packet)
	}
	if err != nil {
		return "", err
	}
	defer func() { _ = f.Close() }()
	file, err := os.CreateTemp(packet, "conversation-*.jsonl")
	if err != nil {
		_ = os.Remove(marker)
		return "", err
	}
	defer func() { _ = os.Remove(file.Name()) }()
	enc := json.NewEncoder(file)
	for _, m := range messages {
		if m.Role != "user" && m.Role != "assistant" {
			err = errors.New("unsupported message role in import")
			break
		}
		err = enc.Encode(map[string]any{"type": m.Role, "cwd": checkout, "sessionId": source, "message": map[string]any{"role": m.Role, "content": []map[string]string{{"type": "text", "text": m.Text}}}})
		if err != nil {
			break
		}
	}
	closeErr := file.Close()
	if err != nil || closeErr != nil {
		_ = os.Remove(marker)
		return "", errors.Join(err, closeErr)
	}
	out, _, err := runCommand("goose", "session", "import", file.Name())
	if err != nil {
		return "", fmt.Errorf("the Goose import may be incomplete in %s: %w", packet, err)
	}
	matches := gooseImportedID.FindSubmatch(out)
	if len(matches) != 2 {
		return "", fmt.Errorf("no destination session ID in the Goose response; inspect goose session list for %s", packet)
	}
	id := string(matches[1])
	if _, err = f.WriteString(id + "\n"); err != nil {
		return "", fmt.Errorf("imported Goose session %s but failed to write its receipt: %w", id, err)
	}
	return id, nil
}

func gooseHandoffConversation(row centerRow) (conversation, error) {
	c := conversation{source: "Goose session export"}
	if !gooseNativeID.MatchString(row.SessionID) {
		return c, errors.New("invalid Goose session ID")
	}
	// The native export also contains tools, provider settings, and hidden messages.
	// Select the visible history on its owner, before SSH returns any bytes.
	const recent = `goose session export --session-id "$1" --format json | jq -ce '{
  id, messages: ([.conversation[]
    | select((.role=="user" or .role=="assistant") and .metadata.userVisible!=false)
    | {role, text: ([.content[]? | select(.type=="text") | .text] | join("\n") | .[:8001])}
    | select(.text!="")][-24:])
}'`
	out, _, err := runAt(row.Host, "sh", "-c", recent, "sh", row.SessionID)
	if err != nil {
		return c, err
	}
	var data struct {
		ID       string
		Messages []reviewMessage
	}
	if err = json.Unmarshal(out, &data); err != nil {
		return c, err
	}
	if data.ID != row.SessionID {
		return c, errors.New("unexpected session ID in Goose export")
	}
	for _, m := range data.Messages {
		switch m.Role {
		case "user":
			c.add("You", m.Text)
		case "assistant":
			c.add("Agent", m.Text)
		}
	}
	return c, nil
}
