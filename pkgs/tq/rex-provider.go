package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strings"

	"github.com/roshbhatia/go-utils/provider"
)

type rexRef struct {
	BlockID string `json:"block_id"`
}

// A queue job must not start a Rex server of its own.
func rex(args ...string) *exec.Cmd {
	return exec.Command("rex", append([]string{"--autostart=false"}, args...)...)
}

func rexLive(ref rexRef) (bool, error) {
	out, err := rex("block", "ls", "--json").Output()
	if err != nil {
		return false, fmt.Errorf("rex unavailable: %w", err)
	}
	var listing struct {
		Blocks []rexRef `json:"blocks"`
	}
	if err = json.Unmarshal(out, &listing); err != nil {
		return false, err
	}
	for _, block := range listing.Blocks {
		if block.BlockID == ref.BlockID {
			return true, nil
		}
	}
	return false, nil
}

func spawnRex(input terminalInput) (rexRef, error) {
	// The attempt record carries the environment, so no login shell is needed.
	args := []string{"run", "--focus=false", "--shell=none", "--cwd", input.Cwd, "--label", input.Title, "--json", "--"}
	command := rex(append(args, input.Argv...)...)
	command.Stderr = os.Stderr
	out, err := command.Output()
	if err != nil {
		return rexRef{}, err
	}
	var created struct {
		BlockIDs []string `json:"block_ids"`
	}
	if err = json.Unmarshal(out, &created); err != nil {
		return rexRef{}, err
	}
	if len(created.BlockIDs) != 1 || created.BlockIDs[0] == "" {
		return rexRef{}, fmt.Errorf("rex run returned %d blocks", len(created.BlockIDs))
	}
	return rexRef{BlockID: created.BlockIDs[0]}, nil
}

func rexAction(capability string, input terminalInput) (terminalResult, error) {
	if capability == "terminal.spawn" {
		if input.Cwd == "" || len(input.Argv) == 0 {
			return terminalResult{}, errors.New("spawn requires working directory and argv")
		}
		ref, err := spawnRex(input)
		if err != nil {
			return terminalResult{}, err
		}
		raw, err := json.Marshal(ref)
		return terminalResult{Reference: raw}, err
	}
	if capability == "terminal.review" {
		command := exec.Command("agent-diff", "--review", "--allow-directory", "--cwd", input.Cwd, "--background")
		if out, err := command.CombinedOutput(); err != nil {
			return terminalResult{}, fmt.Errorf("agent-diff: %w %s", err, strings.TrimSpace(string(out)))
		}
		return terminalResult{}, nil
	}

	var ref rexRef
	if err := json.Unmarshal(input.Reference, &ref); err != nil {
		return terminalResult{}, err
	}
	live, err := rexLive(ref)
	if err != nil || !live {
		return terminalResult{}, err
	}
	switch capability {
	case "terminal.status":
		return terminalResult{Live: true}, nil
	case "terminal.focus":
		err := rex("block", "focus", ref.BlockID).Run()
		return terminalResult{Live: err == nil}, err
	case "terminal.close":
		return terminalResult{}, rex("block", "close", ref.BlockID).Run()
	default:
		return terminalResult{}, fmt.Errorf("unsupported Rex capability %q", capability)
	}
}

func serveRex() error {
	var request provider.Request
	if err := json.NewDecoder(os.Stdin).Decode(&request); err != nil {
		return err
	}
	if request.Version != provider.Version || request.Kind != "request" {
		return errors.New("expected a provider/v1 request")
	}
	result := provider.Result{
		Version: provider.Version, Kind: "result", RequestID: request.RequestID, Status: provider.ResultOK,
	}
	var input terminalInput
	err := json.Unmarshal(request.Input, &input)
	if err == nil {
		var response terminalResult
		response, err = rexAction(request.Capability, input)
		if err == nil {
			result.Output, err = json.Marshal(response)
		}
	}
	if err != nil {
		result.Status, result.Message = provider.ResultError, err.Error()
	}
	return json.NewEncoder(os.Stdout).Encode(result)
}
