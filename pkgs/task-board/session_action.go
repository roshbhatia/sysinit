package main

import (
	"slices"
)

// Read launch arguments and availability from the machine that will run them.
type sessionHarness struct {
	Name            string
	Label           string
	Command         string
	SessionProvider string
	Available       bool
	Launch          struct {
		StartArgs         []string
		ResumeArgs        []string
		IndexedResumeArgs []string
	}
}

func configuredSessionHost(host string) bool {
	return host == "local" || (hostAlias.MatchString(host) && slices.Contains(centerHosts(), host))
}
