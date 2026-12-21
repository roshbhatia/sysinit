package main

import (
	"encoding/json"
	"fmt"
	"regexp"
	"strings"
)

// Remote login shells can be Nushell. Send POSIX script input to sh so every
// message and session ID stays one argument, including quotes and newlines.
func runAt(machine, name string, args ...string) ([]byte, string, error) {
	if machine == "local" {
		return runCommand(name, args...)
	}
	if !hostAlias.MatchString(machine) {
		return nil, "", fmt.Errorf("invalid SSH host %q", machine)
	}
	words := make([]string, 0, len(args)+1)
	for _, word := range append([]string{name}, args...) {
		words = append(words, "'"+strings.ReplaceAll(word, "'", "'\"'\"'")+"'")
	}
	script := "exec " + strings.Join(words, " ") + "\n"
	return runWithTimeout(commandTimeout(name, args), script, "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3", "--", machine, "sh -s")
}

func readAtJSON[T any](machine, name string, args ...string) (T, error) {
	var result T
	out, _, err := runAt(machine, name, args...)
	if err == nil {
		err = json.Unmarshal(out, &result)
	}
	return result, err
}

var captureID = regexp.MustCompile(`^[a-fA-F0-9]{32}$`)
