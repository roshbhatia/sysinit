package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
)

func runSessionCLI(args []string) error {
	if len(args) == 0 {
		return errors.New("choose review, handoff or handoffs")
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
	var host, harness, expect string
	switch action {
	case "handoff":
		flags.StringVar(&host, "to", "", "destination host")
		flags.StringVar(&harness, "harness", "", "destination harness")
		flags.BoolVar(&preview, "preview", false, "show what will transfer")
		flags.BoolVar(&apply, "apply", false, "perform the transfer")
		flags.StringVar(&expect, "expect", "", "apply only if this preview digest still matches")
	case "review", "handoffs":
	default:
		return fmt.Errorf("unknown session action %q", action)
	}
	flags.BoolVar(&outputJSON, "json", false, "write structured output")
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
	if flags.NArg() != 1 {
		return fmt.Errorf("choose one session reference from agents status for %s", action)
	}
	ref := flags.Arg(0)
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
