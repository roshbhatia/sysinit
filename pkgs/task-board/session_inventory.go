package main

import (
	"cmp"
	"encoding/json"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/roshbhatia/go-utils/provider"
)

// References name the store that owns an ID. A pane is a temporary fallback
// for a live agent that hasn't reported a conversation ID.
func sessionRefFor(row centerRow) string {
	if row.Host == "" || row.Agent == "" {
		return ""
	}
	var parts []string
	scoped := row.source == nil && checkoutScopedHarness(row.Agent)
	switch {
	case row.source != nil && row.SessionID != "":
		parts = []string{"provider", row.source.Name, row.Host, row.Agent, row.SessionID}
	case row.source != nil:
		return ""
	case row.SessionID != "" && (!scoped || filepath.IsAbs(row.checkout())):
		parts = []string{"session", row.Host, row.Agent, row.SessionID}
		if scoped {
			parts = append(parts, filepath.Clean(row.checkout()))
		}
	case paneAddress.MatchString(row.Address):
		parts = []string{"pane", row.Host, row.Agent, row.Address}
	default:
		return ""
	}
	for i := range parts {
		parts[i] = url.PathEscape(parts[i])
	}
	return strings.Join(parts, "/")
}

// Parse before any discovery so an untrusted reference cannot select an SSH
// host or a provider command. A provider name is looked up in local manifests.
func parseSessionRef(ref string) ([]string, error) {
	parts := strings.Split(ref, "/")
	for i, part := range parts {
		v, err := url.PathUnescape(part)
		if err != nil || v == "" || url.PathEscape(v) != part {
			return nil, fmt.Errorf("invalid session reference %q", ref)
		}
		parts[i] = v
	}
	switch parts[0] {
	case "session":
		if len(parts) == 4 && !checkoutScopedHarness(parts[2]) {
			return parts, nil
		}
		if len(parts) == 5 && checkoutScopedHarness(parts[2]) && filepath.IsAbs(parts[4]) && filepath.Clean(parts[4]) == parts[4] {
			return parts, nil
		}
	case "pane":
		if len(parts) == 4 {
			return parts, nil
		}
	case "provider":
		if len(parts) == 5 {
			return parts, nil
		}
	}
	return nil, fmt.Errorf("invalid session reference %q; copy a reference from agents sessions", ref)
}

func resolveSessionRef(ref string) (centerRow, error) {
	parts, err := parseSessionRef(ref)
	if err != nil {
		return centerRow{}, err
	}
	var rows []centerRow
	var diagnostics []string
	switch parts[0] {
	case "session", "pane":
		host := parts[1]
		if !configuredSessionHost(host) {
			return centerRow{}, fmt.Errorf("session host %q is not configured", host)
		}
		if parts[0] == "pane" {
			rows, diagnostics = discoverMachineActivity(host)
			break
		}
		checkout := ""
		if len(parts) == 5 {
			checkout = parts[4]
		}
		// Resolve only the named harness. Starting every native index to open a
		// known conversation makes a slow, unrelated installation delay Review.
		rows, diagnostics = readSessionSources(func() ([]centerRow, []string) { return discoverMachineActivity(host) }, func() ([]centerRow, []string) {
			native, err := resolveNativeSession(host, parts[2], parts[3], checkout)
			if err != nil {
				return nil, []string{err.Error()}
			}
			return []centerRow{native}, nil
		})
		rows = mergeSessionRows(rows)
	case "provider":
		rows, diagnostics = discoverProviderSessions(parts[1])
	}
	for _, row := range rows {
		if sessionRefFor(row) == ref {
			return row, nil
		}
	}
	if len(diagnostics) > 0 {
		return centerRow{}, fmt.Errorf("session %q unavailable (%s)", ref, strings.Join(diagnostics, "; "))
	}
	return centerRow{}, fmt.Errorf("session %q is no longer in the owner's inventory", ref)
}

func listSessionRows(host, repo string) ([]centerRow, []string) {
	hosts := centerHosts()
	var reads []func() ([]centerRow, []string)
	for _, machine := range append([]string{"local"}, hosts...) {
		if host == "" || host == machine {
			reads = append(reads, func() ([]centerRow, []string) { return discoverMachineSessions(machine) })
		}
	}
	hostedOnly := host == "cloud" && !slices.Contains(hosts, host)
	if host == "" || (host != "local" && !slices.Contains(hosts, host)) {
		name := ""
		if hostedOnly {
			name = "hosted"
		}
		reads = append(reads, func() ([]centerRow, []string) { return discoverProviderSessions(name) })
	}
	rows, diagnostics := readSessionSources(reads...)
	hasHost := hostedOnly // A configured hosted provider can have zero receipts.
	rows = slices.DeleteFunc(rows, func(row centerRow) bool {
		if host != "" && host != row.Host {
			return true
		}
		hasHost = true
		return sessionRefFor(row) == ""
	})
	if host != "" && host != "local" && !slices.Contains(hosts, host) && !hasHost {
		diagnostics = append(diagnostics, fmt.Sprintf("No configured host or provider location named %q", host))
	}
	rows = mergeSessionRows(rows)
	if repo != "" {
		var failures []string
		rows, failures = sessionsInRepo(repo, rows)
		diagnostics = append(diagnostics, failures...)
	}
	slices.SortStableFunc(rows, func(a, b centerRow) int {
		return cmp.Or(cmp.Compare(centerRank(a.Status), centerRank(b.Status)), cmp.Compare(b.Since, a.Since), strings.Compare(sessionRefFor(a), sessionRefFor(b)))
	})
	return rows, diagnostics
}

func readSessionSources(reads ...func() ([]centerRow, []string)) ([]centerRow, []string) {
	type result struct {
		rows        []centerRow
		diagnostics []string
	}
	results := make([]result, len(reads))
	var group sync.WaitGroup
	for i, read := range reads {
		group.Go(func() { results[i].rows, results[i].diagnostics = read() })
	}
	group.Wait()
	var rows []centerRow
	var diagnostics []string
	for _, result := range results {
		rows = append(rows, result.rows...)
		diagnostics = append(diagnostics, result.diagnostics...)
	}
	return rows, diagnostics
}

func discoverMachineSessions(machine string) ([]centerRow, []string) {
	rows, diagnostics := readSessionSources(func() ([]centerRow, []string) { return discoverMachineActivity(machine) }, func() ([]centerRow, []string) { return readNativeSessions(machine) })
	return mergeSessionRows(rows), diagnostics
}

func discoverMachineActivity(machine string) ([]centerRow, []string) {
	home, _ := os.UserHomeDir()
	var reads []func() ([]centerRow, []string)
	reads = append(reads, func() ([]centerRow, []string) {
		args := []string{"attention", "--json"}
		if machine != "local" {
			args = append(args, machine)
		}
		snapshot, err := readJSON[attentionSnapshot]("agents", args...)
		if err != nil {
			return nil, []string{machine + " live panes: " + err.Error()}
		}
		var rows []centerRow
		var diagnostics []string
		for _, h := range snapshot.Hosts {
			if h.Host == machine && h.State != "fresh" {
				diagnostics = append(diagnostics, machine+" live panes: "+h.State)
			}
		}
		for _, row := range snapshot.Agents {
			if row.Host != machine {
				continue
			}
			row.remote = machine != "local"
			row.ID = row.Address
			if row.ID == "" {
				row.ID = fmt.Sprintf("%s:%d", machine, row.PaneID)
			}
			parts := strings.Split(row.PaneTitle, " | ")
			if len(parts) >= 4 && strings.EqualFold(parts[len(parts)-2], row.Agent) {
				row.PaneTitle = strings.Join(parts[1:len(parts)-2], " | ")
			}
			if strings.EqualFold(row.PaneTitle, row.Agent) {
				row.PaneTitle = ""
			}
			row.Title = cmp.Or(row.Title, row.PaneTitle, row.Request, row.checkout(), row.Workspace, row.Agent)
			if machine == "local" {
				row.Area = (task{Repo: row.checkout()}).area(home)
			}
			rows = append(rows, row)
		}
		return rows, diagnostics
	}, func() ([]centerRow, []string) {
		threads, err := readAtJSON[[]capturedThread](machine, "atuin", "threads", "list", "--this-host", "--style", "json")
		if err != nil {
			return nil, []string{machine + " captured conversations: " + err.Error()}
		}
		// Atuin includes pre-host-ID records with --this-host. All returned rows
		// belong to this store. Its list is newest first when a native ID recurs.
		for i := range threads {
			threads[i].Host = machine
		}
		return addCapturedThreads(nil, threads, machine, home, machine), nil
	})
	if machine == "local" {
		reads = append(reads, func() ([]centerRow, []string) {
			workspaces, err := readJSON[[]workspace]("agent-workspace", "list")
			if err != nil {
				return nil, []string{"local saved workspaces: " + err.Error()}
			}
			var rows []centerRow
			for _, w := range workspaces {
				if w.ID == "" || w.sessionID() == "" {
					continue
				}
				rows = append(rows, centerRow{ID: "saved:" + w.ID, Title: filepath.Base(w.Cwd), TaskID: w.Task, Host: machine, Agent: w.Agent, Status: "saved", Repo: w.Cwd, Area: (task{Repo: w.Cwd}).area(home), SessionID: w.sessionID(), saved: w.ID})
			}
			return rows, nil
		})
	}
	rows, diagnostics := readSessionSources(reads...)
	for _, saved := range savedHandoffRows() {
		if saved.Host == machine && saved.source == nil {
			rows = append(rows, saved)
		}
	}
	return mergeSessionRows(rows), diagnostics
}

func discoverProviderSessions(name string) ([]centerRow, []string) {
	manifests, err := centerProviders()
	if err != nil {
		return nil, []string{"Session providers: " + err.Error()}
	}
	var reads []func() ([]centerRow, []string)
	for _, loaded := range manifests {
		manifest := loaded.Manifest
		if name != "" && name != manifest.Name {
			continue
		}
		if _, ok := manifest.Actions["agent-center.discover"]; !ok {
			continue
		}
		reads = append(reads, func() ([]centerRow, []string) { return readProviderSessions(manifest) })
	}
	if name != "" && len(reads) == 0 {
		return nil, []string{fmt.Sprintf("Session provider %q is unavailable", name)}
	}
	return readSessionSources(reads...)
}

func readProviderSessions(manifest provider.Manifest) ([]centerRow, []string) {
	frame, err := centerProviderResult(manifest, "discover", map[string]string{"session_id": ""})
	var rows []centerRow
	if err == nil {
		err = json.Unmarshal(frame.Output, &rows)
	}
	if err != nil {
		return nil, []string{manifest.Name + ": " + err.Error()}
	}
	seen := map[string]bool{}
	var result []centerRow
	for _, row := range rows {
		if row.ID == "" || row.Title == "" || seen[row.ID] {
			continue
		}
		seen[row.ID] = true
		row.ID = manifest.Name + ":" + row.ID
		row.source = &manifest
		row.Area = "unclassified"
		result = append(result, row)
	}
	if frame.Metadata["partial"] == "true" && frame.Message != "" {
		return result, []string{manifest.Name + ": " + clean(frame.Message)}
	}
	return result, nil
}

func mergeSessionRows(rows []centerRow) []centerRow {
	positions := map[string]int{}
	result := make([]centerRow, 0, len(rows))
	for _, row := range rows {
		ref := sessionRefFor(row)
		if ref == "" {
			result = append(result, row)
			continue
		}
		if row.ID == "" {
			row.ID = ref
		}
		i, ok := positions[ref]
		if !ok {
			positions[ref] = len(result)
			result = append(result, row)
			continue
		}
		result[i] = mergeSessionEvidence(result[i], row)
	}
	home, _ := os.UserHomeDir()
	for i := range result {
		row := &result[i]
		if row.Area == "" {
			row.Area = "unclassified"
			if row.Host == "local" && row.source == nil {
				row.Area = (task{Repo: row.checkout()}).area(home)
			}
		}
	}
	return result
}

func mergeSessionEvidence(a, b centerRow) centerRow {
	// Keep the live owner's status and attachment. For saved copies, prefer
	// the latest title and checkout, then fill missing evidence from the other.
	aLive, bLive := a.Status != "saved", b.Status != "saved"
	if (!aLive && bLive) || (aLive == bLive && b.Since > a.Since) {
		a, b = b, a
	}
	a.Title = cmp.Or(a.Title, b.Title)
	a.TaskID = cmp.Or(a.TaskID, b.TaskID)
	a.Repo = cmp.Or(a.Repo, b.Repo)
	a.Worktree = cmp.Or(a.Worktree, b.Worktree)
	a.Branch = cmp.Or(a.Branch, b.Branch)
	a.Area = cmp.Or(a.Area, b.Area)
	a.saved = cmp.Or(a.saved, b.saved)
	a.nativePath = cmp.Or(a.nativePath, b.nativePath)
	a.Review = cmp.Or(a.Review, b.Review)
	a.Plan = cmp.Or(a.Plan, b.Plan)
	if a.capture == "" {
		a.capture, a.lastReply, a.messages = b.capture, b.lastReply, b.messages
	}
	return a
}

func sessionSummary(row centerRow) map[string]any {
	out := map[string]any{
		"ref": sessionRefFor(row), "host": row.Host, "harness": row.Agent, "session_id": row.SessionID,
		"title": row.Title, "status": row.Status, "reason": row.Reason,
		"repo": row.Repo, "worktree": row.Worktree, "branch": row.Branch, "task": row.TaskID,
		"actions": map[string]bool{"review": true, "attach": row.canAttachSession(), "resume": row.canResumeSession()},
	}
	if row.source != nil {
		out["provider"] = row.source.Name
	}
	if row.Address != "" {
		out["address"] = row.Address
	}
	if row.capture != "" {
		out["capture_id"] = row.capture
	}
	if row.Since > 0 {
		out["updated_at"] = time.Unix(row.Since, 0).UTC().Format(time.RFC3339)
	}
	return out
}

// Compare Git's common directory on one machine and its origin across machines.
// A checkout under a different home directory can belong to the same project.
func sessionsInRepo(directory string, rows []centerRow) ([]centerRow, []string) {
	root, err := filepath.Abs(directory)
	if err != nil {
		return nil, []string{err.Error()}
	}
	info, err := os.Stat(root)
	if err != nil {
		return nil, []string{err.Error()}
	}
	if !info.IsDir() {
		return nil, []string{fmt.Sprintf("repository path %q is not a directory", root)}
	}
	gitInRoot := func(args ...string) (string, error) {
		prefix := []string{"-u", "GIT_DIR", "-u", "GIT_WORK_TREE", "-u", "GIT_INDEX_FILE", "git", "-C", root}
		out, _, err := runCommand("env", append(prefix, args...)...)
		return strings.TrimSpace(string(out)), err
	}
	common, _ := gitInRoot("rev-parse", "--path-format=absolute", "--git-common-dir")
	origin, _ := gitInRoot("config", "--get", "remote.origin.url")
	origin = sessionOriginID(origin)
	// Restrict local filesystem access to the selected Git worktrees. Archived
	// conversations may belong to unrelated, OS-protected folders on macOS.
	worktrees := []string{root}
	if common != "" {
		list, err := gitInRoot("worktree", "list", "--porcelain", "-z")
		if err != nil {
			return nil, []string{err.Error()}
		}
		for field := range strings.SplitSeq(list, "\x00") {
			if dir, ok := strings.CutPrefix(field, "worktree "); ok && !slices.Contains(worktrees, dir) {
				worktrees = append(worktrees, dir)
			}
		}
		// Git reports physical paths, while a session may retain the shell's
		// spelling (for example /var instead of /private/var on macOS).
		if realRoot, err := filepath.EvalSymlinks(root); err == nil && root != realRoot {
			for _, dir := range worktrees {
				if !sameCheckout(dir, realRoot) {
					continue
				}
				relative, err := filepath.Rel(realRoot, dir)
				if err != nil {
					continue
				}
				alias := filepath.Join(root, relative)
				if physical, err := filepath.EvalSymlinks(alias); err == nil && physical == dir {
					worktrees = append(worktrees, alias)
				}
			}
		}
	}
	grouped := map[string][]centerRow{}
	for _, r := range rows {
		machine := r.Host
		if r.source != nil {
			if r.source.Name != "hosted" {
				continue
			}
			// Hosted receipts identify the submitting checkout on this machine.
			machine = "local"
		}
		if !filepath.IsAbs(r.checkout()) {
			continue
		}
		if machine == "local" && !slices.ContainsFunc(worktrees, func(w string) bool { return sameCheckout(w, r.checkout()) }) {
			continue
		}
		grouped[machine] = append(grouped[machine], r)
	}
	var reads []func() ([]centerRow, []string)
	for machine, candidates := range grouped {
		if machine != "local" && origin == "" {
			continue
		}
		reads = append(reads, func() ([]centerRow, []string) {
			dirs := map[string]bool{}
			var paths []string
			for _, r := range candidates {
				dir := r.checkout()
				if !dirs[dir] {
					dirs[dir] = true
					paths = append(paths, dir)
				}
			}
			projects, err := sessionCheckoutIDs(machine, paths)
			if err != nil {
				return nil, []string{machine + " repository filter: " + err.Error()}
			}
			var result []centerRow
			for _, r := range candidates {
				dir := r.checkout()
				matched := projects[dir] == origin && origin != ""
				if machine == "local" {
					matched = projects[dir] == common || filepath.Clean(dir) == root
				}
				if matched {
					result = append(result, r)
				}
			}
			return result, nil
		})
	}
	return readSessionSources(reads...)
}

// One SSH call per host and one Git read per distinct directory. Nushell caps
// concurrent Git reads so long-lived histories do not spawn a process per row.
func sessionCheckoutIDs(machine string, dirs []string) (map[string]string, error) {
	const inspect = `let request = $in | from json
hide-env --ignore-errors GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
$request.dirs | par-each --threads 4 {|dir|
 let result = (^git -C $dir ...$request.args | complete)
 {dir: $dir, value: ($result.stdout | str trim)}
} | to json --raw`
	args := []string{"config", "--get", "remote.origin.url"}
	if machine == "local" {
		args = []string{"rev-parse", "--path-format=absolute", "--git-common-dir"}
	}
	input, err := json.Marshal(map[string][]string{"dirs": dirs, "args": args})
	if err != nil {
		return nil, err
	}
	// SSH uses stdin for the quoted script, so pass the JSON as one argument.
	const pipe = `printf '%s' "$1" | nu --no-config-file --stdin -c "$2"`
	records, err := readAtJSON[[]struct{ Dir, Value string }](machine, "sh", "-c", pipe, "sh", string(input), inspect)
	if err != nil {
		return nil, err
	}
	result := make(map[string]string, len(records))
	for _, record := range records {
		value := record.Value
		if machine != "local" {
			value = sessionOriginID(value)
		}
		result[record.Dir] = value
	}
	return result, nil
}

func sessionOriginID(raw string) string {
	if raw == "" {
		return ""
	}
	var host, path string
	if strings.Contains(raw, "://") {
		u, err := url.Parse(raw)
		if err != nil || u.Hostname() == "" {
			return ""
		}
		host, path = u.Host, u.Path
	} else {
		var ok bool
		host, path, ok = strings.Cut(raw, ":")
		if !ok || strings.Contains(host, "/") {
			return ""
		}
		if _, h, ok := strings.Cut(host, "@"); ok {
			host = h
		}
	}
	path = strings.TrimSuffix(strings.Trim(strings.TrimSpace(path), "/"), ".git")
	if host == "" || path == "" {
		return ""
	}
	return strings.ToLower(host) + "/" + path
}
