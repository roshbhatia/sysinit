package statusline

import (
	"os"
	"testing"
)

func TestWholePercentDropsTheFraction(t *testing.T) {
	for in, want := range map[string]string{
		"42.7": "42",
		"42":   "42",
		"0.1":  "0",
		"":     "",
		"100":  "100",
	} {
		if got := wholePercent(in); got != want {
			t.Errorf("wholePercent(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestMalformedPayloadRendersNothingRatherThanFailing(t *testing.T) {
	for _, body := range []string{"not json", "", "[]"} {
		r, w, err := os.Pipe()
		if err != nil {
			t.Fatal(err)
		}
		if _, err := w.WriteString(body); err != nil {
			t.Fatal(err)
		}
		if err := w.Close(); err != nil {
			t.Fatal(err)
		}
		old := os.Stdin
		os.Stdin = r
		code := Run(nil)
		os.Stdin = old
		if code != 0 {
			t.Errorf("Run returned %d for payload %q", code, body)
		}
	}
}
