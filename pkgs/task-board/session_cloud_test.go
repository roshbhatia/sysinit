package main

import (
	"bytes"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/roshbhatia/go-utils/provider"
)

func TestCloudAcknowledgementStreamsBeforeExit(t *testing.T) {
	in, producer := io.Pipe()
	out, display := io.Pipe()
	defer func() { _ = producer.Close(); _ = out.Close() }()
	written := make(chan string, 1)
	finished := make(chan error, 1)
	go func() {
		finished <- captureCloudAcknowledgement(in, display, cloudLaunch{Format: "thread.started", ID: regexp.MustCompile(`^demo-[0-9]+$`)}, func(id string) error { written <- id; return nil })
	}()
	const prefix = `{"type":"thread.started",`
	go func() { _, _ = io.WriteString(producer, prefix) }()
	part := make([]byte, len(prefix))
	if _, err := io.ReadFull(out, part); err != nil || string(part) != prefix {
		t.Fatal("partial native output did not reach stdout", err)
	}
	const rest = "\"thread_id\":\"demo-101\"}\n"
	go func() { _, _ = io.WriteString(producer, rest) }()
	part = make([]byte, len(rest))
	if _, err := io.ReadFull(out, part); err != nil {
		t.Fatal(err)
	}
	select {
	case id := <-written:
		if id != "demo-101" {
			t.Fatal(id)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("waited for client exit before recording a confirmed ID")
	}
	tail := "ordinary native output\n"
	go func() { _, _ = io.WriteString(producer, tail); _ = producer.Close() }()
	part = make([]byte, len(tail))
	if _, err := io.ReadFull(out, part); err != nil || string(part) != tail {
		t.Fatal("native output changed after acknowledgement", err)
	}
	if err := <-finished; err != nil {
		t.Fatal(err)
	}
}

func TestCloudAcknowledgementChecksProviderEnvelope(t *testing.T) {
	for _, tc := range []struct{ format, input, id string }{
		{"result.success", `{"ok":true,"session_id":"session_123","url":"https://example.invalid"}`, "session_123"},
		{"result.success", `{"ok":false,"session_id":"session_123","error":"archived"}`, ""},
		{"result.success", `{"type":"result","subtype":"error","session_id":"session_123"}`, ""},
		{"result.success", `{"session_id":"session_123"}`, ""},
		{"result.success", `{"ok":true,"session_id":"--latest"}`, ""},
		{"thread.started", `{"type":"item.completed","thread_id":"session_123"}`, ""},
		{"thread.started", "leading non-JSON output\n", ""},
	} {
		var output bytes.Buffer
		id := ""
		err := captureCloudAcknowledgement(strings.NewReader(tc.input), &output, cloudLaunch{Format: tc.format, ID: regexp.MustCompile(`^session_[0-9]+$`)}, func(s string) error { id = s; return nil })
		if id != tc.id || (err != nil) != (tc.id == "") || output.String() != tc.input {
			t.Fatalf("%s: id %q, error %v, output %q", tc.format, id, err, output.String())
		}
	}
}

func TestCloudProviderRestoresAcknowledgedSession(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	r := cloudReceipt{Harness: "claude", SessionID: "session_123", Environment: "env_4", Repository: "/source", Revision: "abcd", Observed: time.Now().UTC()}
	if err := saveCloudReceipt(r); err != nil {
		t.Fatal(err)
	}
	dir, err := cloudReceiptDirectory()
	if err != nil {
		t.Fatal(err)
	}
	entries, err := os.ReadDir(dir)
	if err != nil || len(entries) != 1 || entries[0].Name() != r.key()+".json" {
		t.Fatal(entries, err)
	}
	file := filepath.Join(dir, entries[0].Name())
	info, err := os.Stat(file)
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatal("receipt permissions", info, err)
	}
	raw, err := os.ReadFile(file)
	var fields map[string]any
	if err != nil || json.Unmarshal(raw, &fields) != nil || len(fields) != 6 {
		t.Fatal("unexpected fields in receipt", fields, err)
	}
	call := func(capability, key string) provider.Result {
		t.Helper()
		input, _ := json.Marshal(map[string]string{"id": key})
		req, _ := json.Marshal(provider.Request{Version: provider.Version, Kind: provider.FrameRequest, RequestID: "test", Capability: "agent-center." + capability, Input: input})
		var stdout bytes.Buffer
		if err := cloudProvider(bytes.NewReader(req), &stdout); err != nil {
			t.Fatal(err)
		}
		var result provider.Result
		if err := json.Unmarshal(stdout.Bytes(), &result); err != nil {
			t.Fatal(err)
		}
		return result
	}
	var rows []centerRow
	list := call("discover", "")
	if list.Status != provider.ResultOK || json.Unmarshal(list.Output, &rows) != nil || len(rows) != 1 || rows[0].Status != "unknown" || rows[0].SessionID != r.SessionID || rows[0].Terminal.Attach != r.key() {
		t.Fatal("hosted discovery", list)
	}
	var argv []string
	open := call("terminal", rows[0].Terminal.Attach)
	if open.Status != provider.ResultOK || json.Unmarshal(open.Output, &argv) != nil || !slices.Equal(argv, []string{"agents", "cloud", "claude", "--session", "session_123"}) {
		t.Fatal("attach must open the acknowledged ID", open)
	}
	if bad := call("terminal", "../outside"); bad.Status != provider.ResultError {
		t.Fatal("accepted an invalid receipt", bad)
	}
}

func TestEmptyHostedLocationListsSuccessfully(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("SYSINIT_AGENT_CENTER_PROVIDERS", dir)
	t.Setenv("SYSINIT_AGENT_CENTER_HOSTS", "arrakis")
	manifest := provider.Manifest{
		Version: provider.Version, Name: "hosted", Description: "Hosted receipts",
		Command: []string{"sh", "-c", `cat >/dev/null; echo '{"version":"provider/v1","kind":"result","requestId":"agent-center","status":"ok","output":[]}'`},
		Actions: map[string]provider.Action{"agent-center.discover": {Description: "List receipts"}},
	}
	encoded, err := json.Marshal(manifest)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "hosted.json"), encoded, 0600); err != nil {
		t.Fatal(err)
	}
	rows, diagnostics := listSessionRows("cloud", "")
	if len(rows) != 0 || len(diagnostics) != 0 {
		t.Fatalf("empty hosted location returned %d rows, %v", len(rows), diagnostics)
	}
}
