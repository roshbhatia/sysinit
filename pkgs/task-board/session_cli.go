package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"syscall"
	"text/tabwriter"
)

func runSessionCLI(args []string) error {
	if len(args) == 0 {
		return errors.New("choose sessions, review, attach, resume, handoff or new")
	}
	action := args[0]
	if action == "cloud-receipt" {
		return runCloudReceipt(args[1:])
	}
	if action == "check-transfer" && len(args) == 1 {
		cwd, err := os.Getwd()
		if err != nil {
			return err
		}
		_, _, err = handoffPersonalRepository(centerRow{Host: "local", Repo: cwd})
		return err
	}
	flags := flag.NewFlagSet("agents "+action, flag.ContinueOnError)
	var outputJSON, preview, apply bool
	var host, repo, harness, expect string
	switch action {
	case "sessions", "new":
		flags.StringVar(&host, "host", "", "configured session host")
		flags.StringVar(&repo, "repo", "", "repository or checkout path")
	case "handoff":
		flags.StringVar(&host, "to", "", "destination host")
		flags.StringVar(&harness, "harness", "", "destination harness")
		flags.BoolVar(&preview, "preview", false, "show what will transfer")
		flags.BoolVar(&apply, "apply", false, "perform the transfer")
		flags.StringVar(&expect, "expect", "", "apply only if this preview digest still matches")
	case "review", "attach", "resume", "handoffs":
	default:
		return fmt.Errorf("unknown session action %q", action)
	}
	if action == "sessions" || action == "review" || action == "handoff" || action == "handoffs" {
		flags.BoolVar(&outputJSON, "json", false, "write structured output")
	}
	if err := flags.Parse(args[1:]); err != nil {
		return err
	}
	if action == "handoffs" {
		if flags.NArg() != 0 {
			return errors.New("agents handoffs accepts no session argument")
		}
		items, err := listHandoffs()
		if err != nil {
			return err
		}
		if items == nil {
			items = []sessionHandoff{}
		}
		if outputJSON {
			return json.NewEncoder(os.Stdout).Encode(items)
		}
		if len(items) == 0 {
			fmt.Println("No completed handoffs.")
		}
		for _, h := range items {
			fmt.Println(h.String())
		}
		return nil
	}
	if action == "sessions" {
		if flags.NArg() != 0 {
			return errors.New("use --host or --repo to filter sessions")
		}
		rows, diagnostics := listSessionRows(host, repo)
		if diagnostics == nil {
			diagnostics = []string{}
		}
		var incomplete error
		if host != "" && len(rows) == 0 && len(diagnostics) > 0 {
			incomplete = fmt.Errorf("could not establish a complete session list for %q", host)
		}
		if outputJSON {
			items := make([]map[string]any, 0, len(rows))
			for _, row := range rows {
				items = append(items, sessionSummary(row))
			}
			if err := json.NewEncoder(os.Stdout).Encode(map[string]any{"schema": "sysinit.agent-sessions/v1", "sessions": items, "diagnostics": diagnostics}); err != nil {
				return err
			}
			return incomplete
		}
		for _, diagnostic := range diagnostics {
			fmt.Fprintln(os.Stderr, clean(diagnostic))
		}
		if len(rows) == 0 {
			fmt.Println("No matching sessions.")
			return incomplete
		}
		table := tabwriter.NewWriter(os.Stdout, 0, 4, 2, ' ', 0)
		if _, err := fmt.Fprintln(table, "HOST\tHARNESS\tSTATUS\tTITLE\tSESSION"); err != nil {
			return err
		}
		for _, row := range rows {
			if _, err := fmt.Fprintf(table, "%s\t%s\t%s\t%s\t%s\n", clean(row.Host), clean(row.Agent), clean(row.Status), clean(row.Title), sessionRefFor(row)); err != nil {
				return err
			}
		}
		return table.Flush()
	}
	if flags.NArg() != 1 {
		if action == "new" {
			return errors.New("choose a harness with agents new HARNESS")
		}
		return fmt.Errorf("choose one session reference from agents sessions for %s", action)
	}
	ref := flags.Arg(0)
	if action == "new" {
		if host == "" {
			host = "local"
		}
		return runSessionProcess(newSessionCommand(host, ref, repo))
	}
	if action == "handoff" {
		if preview && apply || expect != "" && !apply {
			return errors.New("choose --preview or --apply [--expect DIGEST]")
		}
		if host == "" || harness == "" {
			return errors.New("choose a destination with --to HOST --harness HARNESS")
		}
	}
	var row centerRow
	var err error
	if action == "handoff" {
		row, err = handoffSourceRef(ref, host)
	} else {
		row, err = resolveSessionRef(ref)
	}
	if err != nil {
		return err
	}
	switch action {
	case "attach", "resume":
		return runSessionProcess(attachSessionCommand(row, action == "resume"))
	case "review":
		r, err := reviewSession(row)
		if err != nil {
			return err
		}
		return printSessionResult(r, outputJSON)
	case "handoff":
		h, err := handoffSession(row, host, harness, apply && expect == "")
		if err == nil && expect != "" {
			if h.Digest != expect {
				return errors.New("handoff changed since preview. Preview it again before applying")
			}
			// h was just refreshed from its owner and matches the user's digest.
			h, err = dispatchHandoff(h)
		}
		if err != nil {
			return err
		}
		return printSessionResult(h, outputJSON)
	}
	return nil
}

func printSessionResult(result fmt.Stringer, outputJSON bool) error {
	if outputJSON {
		return json.NewEncoder(os.Stdout).Encode(result)
	}
	_, err := fmt.Fprintln(os.Stdout, result.String())
	return err
}

func runSessionProcess(cmd *exec.Cmd, err error) error {
	if err != nil || cmd == nil {
		return err
	}
	if cmd.Err != nil {
		return cmd.Err
	}
	env := cmd.Environ()
	if cmd.Dir != "" {
		if err := os.Chdir(cmd.Dir); err != nil {
			return err
		}
	}
	return syscall.Exec(cmd.Path, cmd.Args, env)
}
