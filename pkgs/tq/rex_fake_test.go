package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

var errFakeNotFound = errors.New("fake rex: target not found")

// fakeRex stands in for the rex CLI: each block is a detached process that
// owns a pseudoterminal, as a Rex server would. With TQ_FAKE_REX_SESSIONS set
// it has several sessions and, like Rex, refuses a call that names none.
func fakeRex(args []string) error {
	state := os.Getenv("TQ_FAKE_REX")
	if len(args) > 0 && args[0] == "--autostart=false" {
		args = args[1:]
	}
	options := args
	for i, arg := range args {
		if arg == "--" {
			options = args[:i]
			break
		}
	}
	session := ""
	for i, arg := range options[:len(options)-1] {
		if arg == "-s" {
			session = options[i+1]
		}
	}
	target := strings.Join(args[:min(2, len(args))], " ")
	// "block ls" is the fixture's own view of every block.
	if os.Getenv("TQ_FAKE_REX_SESSIONS") != "" && session == "" && (args[0] == "run" || target != "block ls" && args[0] == "block") {
		return fmt.Errorf("%w: session target default is ambiguous", errFakeNotFound)
	}
	block := func(id string) string { return filepath.Join(state, strings.TrimPrefix(id, "block:")) }
	flagValue := func(name string) string {
		for i, arg := range args[:len(args)-1] {
			if arg == name {
				return args[i+1]
			}
		}
		return ""
	}
	live := func(id string) (int, error) {
		raw, err := os.ReadFile(block(id) + ".pid")
		pid, _ := strconv.Atoi(string(raw))
		if err != nil || pid <= 0 || syscall.Kill(pid, 0) != nil {
			return 0, errFakeNotFound
		}
		return pid, nil
	}
	switch target {
	case "block ls":
		blocks := []map[string]string{}
		paths, _ := filepath.Glob(filepath.Join(state, "*.pid"))
		for _, path := range paths {
			raw, _ := os.ReadFile(path)
			pid, _ := strconv.Atoi(string(raw))
			if pid > 0 && syscall.Kill(pid, 0) == nil {
				label, _ := os.ReadFile(strings.TrimSuffix(path, ".pid") + ".label")
				blocks = append(blocks, map[string]string{
					"block_id": "block:" + strings.TrimSuffix(filepath.Base(path), ".pid"), "label": string(label),
				})
			}
		}
		return json.NewEncoder(os.Stdout).Encode(map[string]any{"blocks": blocks})
	case "block inspect":
		if _, err := live(args[len(args)-1]); err != nil {
			return err
		}
		owner, _ := os.ReadFile(block(args[len(args)-1]) + ".session")
		return json.NewEncoder(os.Stdout).Encode(map[string]string{"session_id": string(owner)})
	case "block focus":
		_, err := live(args[len(args)-1])
		return err
	case "block close":
		pid, err := live(args[len(args)-1])
		if err != nil {
			return err
		}
		return syscall.Kill(pid, syscall.SIGTERM)
	}
	switch args[0] {
	case "send", "send-key":
		text := args[len(args)-1]
		if args[0] == "send-key" {
			text = "\r"
		}
		input, err := os.OpenFile(block(flagValue("-b"))+".in", os.O_WRONLY, 0)
		if err != nil {
			return err
		}
		defer func() { _ = input.Close() }()
		_, err = io.WriteString(input, text)
		return err
	case "run":
		separator := 0
		for i, arg := range args {
			if arg == "--" {
				separator = i
				break
			}
		}
		id := uuid()
		if err := errors.Join(
			os.WriteFile(block(id)+".label", []byte(flagValue("--label")), 0600),
			os.WriteFile(block(id)+".session", []byte(session), 0600),
		); err != nil {
			return err
		}
		self, err := os.Executable()
		if err != nil {
			return err
		}
		server := exec.Command(self, append([]string{"serve", id, flagValue("--cwd")}, args[separator+1:]...)...)
		server.Args[0] = "rex"
		server.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
		if err = server.Start(); err != nil {
			return err
		}
		for i := 0; i < 100; i++ {
			if _, err = os.Stat(block(id) + ".pid"); err == nil {
				return json.NewEncoder(os.Stdout).Encode(map[string]any{"block_ids": []string{"block:" + id}})
			}
			time.Sleep(20 * time.Millisecond)
		}
		return errors.New("fake block did not start")
	case "serve":
		master, name, err := openPTY()
		if err != nil {
			return err
		}
		slave, err := os.OpenFile(name, os.O_RDWR|syscall.O_NOCTTY, 0)
		if err != nil {
			return err
		}
		child := exec.Command(args[3], args[4:]...)
		child.Dir = args[2]
		// A block starts from the server's environment, not the caller's.
		child.Env = []string{"HOME=" + os.Getenv("HOME"), "PATH=" + os.Getenv("PATH")}
		child.Stdin, child.Stdout, child.Stderr = slave, slave, slave
		child.SysProcAttr = &syscall.SysProcAttr{Setsid: true, Setctty: true}
		if err = child.Start(); err != nil {
			return err
		}
		_ = slave.Close()
		fifo := block(args[1]) + ".in"
		if err = syscall.Mkfifo(fifo, 0600); err != nil {
			return err
		}
		input, err := os.OpenFile(fifo, os.O_RDWR, 0)
		if err != nil {
			return err
		}
		go func() { _, _ = io.Copy(master, input) }()
		go func() { _, _ = io.Copy(io.Discard, master) }()
		done := make(chan struct{})
		go func() { _ = child.Wait(); close(done) }()
		signals := make(chan os.Signal, 1)
		signal.Notify(signals, syscall.SIGTERM)
		pidfile := block(args[1]) + ".pid"
		if err = os.WriteFile(pidfile, []byte(strconv.Itoa(os.Getpid())), 0600); err != nil {
			return err
		}
		select {
		case <-done:
		case <-signals:
			// Closing the master hangs up the foreground job, as closing a block does.
			_ = child.Process.Kill()
		}
		return os.Remove(pidfile)
	}
	return fmt.Errorf("fake rex: unsupported arguments %q", args)
}
