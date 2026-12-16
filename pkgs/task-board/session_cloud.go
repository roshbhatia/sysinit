package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"github.com/roshbhatia/go-utils/paths"
	"github.com/roshbhatia/go-utils/provider"
)

// Only the originating checkout and a provider-confirmed ID belong in local state.
type cloudReceipt struct {
	Harness     string    `json:"harness"`
	SessionID   string    `json:"session_id"`
	Environment string    `json:"environment"`
	Repository  string    `json:"repository"`
	Revision    string    `json:"revision,omitempty"`
	Observed    time.Time `json:"observed"`
}

func (r cloudReceipt) key() string {
	return fmt.Sprintf("%x", sha256.Sum256([]byte(r.Harness+"\x00"+r.SessionID)))
}

func cloudReceiptDirectory() (string, error) {
	state, err := paths.StateHomeE()
	return filepath.Join(state, "sysinit", "agents", "hosted"), err
}

func prepareCloudReceipt() (*os.File, error) {
	dir, err := cloudReceiptDirectory()
	if err != nil {
		return nil, err
	}
	if err = os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	return os.CreateTemp(dir, ".receipt-*")
}

func (r cloudReceipt) save(f *os.File) error {
	if err := json.NewEncoder(f).Encode(r); err != nil {
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), filepath.Join(filepath.Dir(f.Name()), r.key()+".json"))
}

func readCloudReceipt(dir, key string) (cloudReceipt, error) {
	var r cloudReceipt
	raw, err := hex.DecodeString(key)
	if err != nil || len(raw) != sha256.Size {
		return r, errors.New("invalid hosted receipt key")
	}
	b, err := os.ReadFile(filepath.Join(dir, key+".json"))
	if err != nil {
		return r, err
	}
	if err = json.Unmarshal(b, &r); err != nil {
		return r, err
	}
	if r.Harness == "" || r.SessionID == "" || r.key() != key {
		return r, errors.New("hosted receipt identity mismatch")
	}
	return r, nil
}

func hostedReceiptFor(row centerRow) (cloudReceipt, error) {
	dir, err := cloudReceiptDirectory()
	if err != nil {
		return cloudReceipt{}, err
	}
	key := cloudReceipt{Harness: row.Agent, SessionID: row.SessionID}.key()
	return readCloudReceipt(dir, key)
}

func (r cloudReceipt) row() centerRow {
	row := centerRow{ID: r.key(), Agent: r.Harness, SessionID: r.SessionID, Host: "cloud", Title: fmt.Sprintf("%s · %s", filepath.Base(r.Repository), r.Environment), Status: "unknown", Repo: r.Repository, Since: r.Observed.Unix(), Reason: "Hosted service acknowledged submission; open the session to see its current state."}
	row.Terminal.Attach = r.key()
	return row
}

func cloudProviderOutput(req provider.Request) (any, error) {
	dir, err := cloudReceiptDirectory()
	if err != nil {
		return nil, err
	}
	switch req.Capability {
	case "provider.validate":
		return map[string]bool{"ok": true}, nil
	case "agent-center.discover":
		entries, err := os.ReadDir(dir)
		rows := []centerRow{}
		if errors.Is(err, os.ErrNotExist) {
			return rows, nil
		}
		if err != nil {
			return nil, err
		}
		var failures []error
		for _, entry := range entries {
			if entry.IsDir() || filepath.Ext(entry.Name()) != ".json" {
				continue
			}
			r, err := readCloudReceipt(dir, strings.TrimSuffix(entry.Name(), ".json"))
			if err != nil {
				failures = append(failures, fmt.Errorf("skipped hosted receipt %q: %w", entry.Name(), err))
				continue
			}
			rows = append(rows, r.row())
		}
		return rows, errors.Join(failures...)
	case "agent-center.terminal":
		var input struct{ ID string }
		if err = json.Unmarshal(req.Input, &input); err != nil {
			return nil, err
		}
		r, err := readCloudReceipt(dir, input.ID)
		if err != nil {
			return nil, err
		}
		return []string{"agents", "cloud", r.Harness, "--session", r.SessionID}, nil
	default:
		return nil, fmt.Errorf("unknown hosted session operation %q", req.Capability)
	}
}

func cloudProvider(in io.Reader, out io.Writer) error {
	var req provider.Request
	if err := json.NewDecoder(in).Decode(&req); err != nil {
		return err
	}
	result := provider.Result{Version: provider.Version, Kind: provider.FrameResult, RequestID: req.RequestID, Status: provider.ResultOK}
	if req.Version != provider.Version || req.Kind != provider.FrameRequest || req.RequestID == "" {
		return errors.New("invalid provider request")
	}
	value, err := cloudProviderOutput(req)
	if err != nil {
		result.Message = err.Error()
		if value == nil {
			result.Status = provider.ResultError
		} else {
			result.Metadata = map[string]string{"partial": "true"}
		}
	}
	if value != nil {
		result.Output, err = json.Marshal(value)
		if err != nil {
			return err
		}
	}
	return json.NewEncoder(out).Encode(result)
}

type cloudLaunch struct {
	Command   string
	Submit    []string
	Format    string
	ID        *regexp.Regexp
	AttachURL *regexp.Regexp
}

func lookupCloudLaunch(name string) (cloudLaunch, error) {
	var catalog struct {
		Agents []struct {
			Name, Command string
			Launch        struct {
				Cloud struct {
					Submit                                            []string
					SessionPattern, Acknowledgement, AttachURLPattern string
				}
			}
		}
	}
	raw, err := os.ReadFile(filepath.Join(centerConfigHome(), "sysinit", "agents.json"))
	if err == nil {
		err = json.Unmarshal(raw, &catalog)
	}
	if err != nil {
		return cloudLaunch{}, err
	}
	for _, agent := range catalog.Agents {
		c := agent.Launch.Cloud
		if agent.Name != name || c.SessionPattern == "" || len(c.Submit) == 0 {
			continue
		}
		if c.Acknowledgement != "thread.started" && c.Acknowledgement != "result.success" {
			return cloudLaunch{}, errors.New("unsupported hosted acknowledgement format")
		}
		pattern, err := regexp.Compile(c.SessionPattern)
		launch := cloudLaunch{Command: agent.Command, Submit: c.Submit, Format: c.Acknowledgement, ID: pattern}
		if err == nil && c.AttachURLPattern != "" {
			launch.AttachURL, err = regexp.Compile(c.AttachURLPattern)
		}
		return launch, err
	}
	return cloudLaunch{}, fmt.Errorf("no cloud submission registered for %q", name)
}

// Tee bytes to the caller before decoding. A truncated or non-JSON stream still
// belongs to the native CLI and must reach stdout, even without a usable receipt.
func captureCloudAcknowledgement(in io.Reader, out io.Writer, launch cloudLaunch, record func(string) error) error {
	stream := io.TeeReader(in, out)
	decoder := json.NewDecoder(stream)
	var recordErr error
	confirmed := false
	for {
		var event struct {
			Type, Subtype string
			Thread        string `json:"thread_id"`
			Session       string `json:"session_id"`
			IsError       *bool  `json:"is_error"`
			OK            *bool  `json:"ok"`
		}
		if err := decoder.Decode(&event); err != nil {
			break
		}
		var id string
		switch {
		case launch.Format == "thread.started" && event.Type == "thread.started":
			id = event.Thread
		case launch.Format == "result.success" && (event.IsError == nil || !*event.IsError):
			if event.OK != nil {
				if !*event.OK {
					continue
				}
			} else if event.Type != "result" || event.Subtype != "success" {
				continue
			}
			id = event.Session
		}
		if id != "" && launch.ID.MatchString(id) {
			confirmed = true
			recordErr = record(id)
			break
		}
	}
	_, copyErr := io.Copy(io.Discard, stream)
	if !confirmed {
		recordErr = errors.New("no confirmed hosted session ID; inspect the service before submitting again")
	}
	return errors.Join(recordErr, copyErr)
}

func runCloudSubmission(args []string) error {
	if len(args) < 3 {
		return errors.New("cloud receipt needs harness, environment and native submission arguments")
	}
	harness, environment, argv := args[0], args[1], args[2:]
	launch, err := lookupCloudLaunch(harness)
	if err != nil {
		return err
	}
	if !cloudEnvironmentID.MatchString(environment) || len(argv) != len(launch.Submit) {
		return errors.New("invalid hosted submission arguments")
	}
	for i, word := range launch.Submit {
		switch word {
		case "{prompt}":
			prompt := strings.TrimSpace(argv[i])
			if launch.AttachURL != nil && (launch.ID.MatchString(prompt) || launch.AttachURL.MatchString(prompt)) {
				return errors.New("the provider treats this description as an existing session; use --session ID or describe the new task")
			}
			if prompt != "" && !strings.HasPrefix(argv[i], "-") {
				continue
			}
		case "{environment}":
			if argv[i] == environment {
				continue
			}
		default:
			if word == argv[i] {
				continue
			}
		}
		return errors.New("arguments do not match the registered hosted submission")
	}
	cwd, err := os.Getwd()
	if err != nil {
		return err
	}
	if _, _, err = handoffPersonalRepository(centerRow{Host: "local", Repo: cwd}); err != nil {
		return err
	}
	dir, _, err := runAt("local", "git", "rev-parse", "--show-toplevel")
	if err != nil {
		return err
	}
	rev, _, _ := runAt("local", "git", "rev-parse", "--verify", "HEAD")
	receipt := cloudReceipt{Harness: harness, Environment: environment, Repository: strings.TrimSpace(string(dir)), Revision: strings.TrimSpace(string(rev))}
	file, err := prepareCloudReceipt()
	if err != nil {
		return fmt.Errorf("prepare local receipt before submitting: %w", err)
	}
	defer func() { _ = file.Close(); _ = os.Remove(file.Name()) }()
	cmd := exec.Command(launch.Command, argv...)
	cmd.Stdin, cmd.Stderr = os.Stdin, os.Stderr
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err = cmd.Start(); err != nil {
		return err
	}
	captureErr := captureCloudAcknowledgement(stdout, os.Stdout, launch, func(id string) error {
		receipt.SessionID, receipt.Observed = id, time.Now().UTC()
		if err := receipt.save(file); err != nil {
			return fmt.Errorf("provider acknowledged the session but its local receipt failed; reopen with agents cloud %s --session %s: %w", harness, id, err)
		}
		return nil
	})
	_ = stdout.Close()
	return errors.Join(cmd.Wait(), captureErr)
}

var cloudEnvironmentID = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]*$`)

func runCloudReceipt(args []string) error {
	if len(args) == 1 && args[0] == "provider" {
		return cloudProvider(os.Stdin, os.Stdout)
	}
	if len(args) > 0 && args[0] == "submit" {
		return runCloudSubmission(args[1:])
	}
	return errors.New("choose submit or provider for a hosted receipt")
}
