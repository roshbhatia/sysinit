package main

import (
	"os"
	"path/filepath"
	"testing"
)

func withCheckoutScopedHarnesses(t *testing.T) {
	t.Helper()
	config := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", config)
	dir := filepath.Join(config, "sysinit")
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	content := []byte(`{"agents":[{"name":"pi","sessionScope":"checkout"},{"name":"strands","sessionScope":"checkout"},{"name":"codex","sessionScope":"host"}]}`)
	if err := os.WriteFile(filepath.Join(dir, "agents.json"), content, 0600); err != nil {
		t.Fatal(err)
	}
}

func TestNativeSessionScopesComeFromRegistry(t *testing.T) {
	withCheckoutScopedHarnesses(t)
	if !checkoutScopedHarness("pi") || !checkoutScopedHarness("strands") || checkoutScopedHarness("codex") {
		t.Fatal("native session scope differs from the registry")
	}
}
