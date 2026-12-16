package main

import (
	"os"
	"path/filepath"
	"slices"
	"testing"
)

func TestReviewOnlyReadsLinkedCaptureInItsCheckout(t *testing.T) {
	withCheckoutScopedHarnesses(t)
	dir := t.TempDir()
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
	marker := filepath.Join(dir, "called")
	t.Setenv("CAPTURE_MARKER", marker)
	const fake = "#!/bin/sh\ntouch \"$CAPTURE_MARKER\"\nprintf '%s' '{\"session\":{\"harness\":\"pi\",\"session_id\":\"custom\",\"cwd\":\"/B\",\"atuin_id\":\"captureB\"},\"messages\":[{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"only B\"}]}]}'\n"
	if err := os.WriteFile(filepath.Join(dir, "atuin"), []byte(fake), 0700); err != nil {
		t.Fatal(err)
	}
	row := centerRow{Host: "local", Agent: "pi", SessionID: "custom", Repo: "/A"}
	if _, err := capturedConversation(row); err == nil {
		t.Fatal("capture without verified host ownership was read")
	}
	if _, err := os.Stat(marker); !os.IsNotExist(err) {
		t.Fatalf("capture reader called without linked capture: %v", err)
	}
	row.capture = "captureB"
	if c, err := capturedConversation(row); err == nil || len(c.events) != 0 {
		t.Fatal("accepted another checkout's conversation", c, err)
	}
	row.Repo = "/B"
	if c, err := capturedConversation(row); err != nil || len(c.events) != 1 || c.events[0].text != "only B" {
		t.Fatal("owner's capture unavailable", c, err)
	}
}

func TestSessionPaneActionsCarryScopedIdentity(t *testing.T) {
	withCheckoutScopedHarnesses(t)
	row := centerRow{Host: "arrakis", Agent: "pi", SessionID: "custom", Repo: "/checkout", Address: "pane:fixture"}
	for _, verb := range []string{"--focus", "--read"} {
		want := []string{"attention", verb, row.Address, "--harness", "pi", "--session-id", "custom", "--checkout", "/checkout", "arrakis"}
		if got := sessionPaneArgs(row, verb); !slices.Equal(got, want) {
			t.Fatalf("got %v, want %v", got, want)
		}
	}
}
