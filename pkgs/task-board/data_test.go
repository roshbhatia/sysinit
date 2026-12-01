package main

import (
	"encoding/json"
	"strings"
	"testing"
	"time"
)

func TestProjectBoardUsesOwnerStateAndLatestAttempt(t *testing.T) {
	first, second := 90, 1
	older, newer := time.Unix(1, 0), time.Unix(2, 0)
	data := projectBoard([]task{
		{UUID: "ready", Urgency: 10},
		{UUID: "working", Start: "now"},
		{UUID: "blocked", Start: "now", Tags: []string{"review"}},
		{UUID: "review", Start: "now", PullRequest: "pr"},
		{UUID: "obsolete-tags", Tags: []string{"review", "blocked"}},
		{UUID: "old-review"},
		{UUID: "preparing"},
		{UUID: "uncertain"},
		{UUID: "dated"},
		{UUID: "backlog", LinearState: "backlog"},
		{UUID: "wait", Status: "waiting"},
		{UUID: "idea", Kind: "idea"},
		{UUID: "unassigned", LinearAssigned: "no"},
	}, []task{{UUID: "blocked"}}, []attempt{
		{ID: "late", Task: "old-review", Sequence: 2, PueueID: &second},
		{ID: "early", Task: "old-review", Sequence: 1, PueueID: &first, Review: true},
		{ID: "preparing", Task: "preparing", Sequence: 3},
		{ID: "legacy", Task: "preparing", PueueID: &first, Review: true},
		{ID: "uncertain-a", Task: "uncertain", CreatedAt: older, PueueID: &first, Review: true},
		{ID: "uncertain-b", Task: "uncertain", PueueID: &second},
		{ID: "dated-old", Task: "dated", CreatedAt: older, PueueID: &first},
		{ID: "dated-new", Task: "dated", CreatedAt: newer, PueueID: &second, Review: true, Cwd: "/checkout"},
		{ID: "blocked-review", Task: "blocked", Review: true},
	}, []workspace{{ID: "workspace", Task: "review"}}, map[string]bool{"pr": true}, "test")
	for i, want := range []string{"ready,dated,obsolete-tags,old-review,preparing,uncertain", "working", "blocked,wait", "review", "backlog"} {
		var got []string
		for _, c := range data.Lanes[i].Cards {
			got = append(got, c.Task.UUID)
		}
		if joined := strings.Join(got, ","); joined != want {
			t.Fatalf("lane %s got %s, want %s", data.Lanes[i].Name, joined, want)
		}
	}
	for i, want := range []string{"dated-new", "late", "preparing"} {
		if got := data.Lanes[0].Cards[[]int{1, 3, 4}[i]].Attempt; got == nil || got.ID != want {
			t.Fatalf("wrong latest attempt: %v, want %s", got, want)
		}
	}
	if data.Lanes[0].Cards[5].Attempt != nil || len(data.Errors) != 1 || !strings.Contains(data.Errors[0], "uncertain") {
		t.Fatalf("ambiguous legacy attempts should be reported: %+v", data)
	}
	if workspaces := data.Lanes[3].Cards[0].Workspaces; len(workspaces) != 1 || workspaces[0].ID != "workspace" {
		t.Fatalf("incorrect workspace association: %v", workspaces)
	}
}

func TestReviewDirectory(t *testing.T) {
	for _, tc := range []struct {
		name       string
		attempt    *attempt
		workspaces []workspace
		repo, want string
	}{
		{name: "queued checkout", attempt: &attempt{Cwd: "/checkout"}, repo: "/repo", want: "/checkout"},
		{name: "linked workspace", workspaces: []workspace{{Cwd: "/workspace"}}, repo: "/repo", want: "/workspace"},
		{name: "plain directory", repo: "/some folder", want: "/some folder"},
		{name: "missing directory"},
		{name: "relative directory", repo: "relative"},
		{name: "ambiguous workspaces", workspaces: []workspace{{Cwd: "/first"}, {Cwd: "/second"}}, repo: "/repo"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := card{Task: task{Repo: tc.repo}, Attempt: tc.attempt, Workspaces: tc.workspaces}
			got, err := c.reviewDirectory()
			if got != tc.want || (err != nil) != (tc.want == "") {
				t.Fatalf("reviewDirectory() = %q, %v; want %q", got, err, tc.want)
			}
		})
	}
}

func TestProjectBoardShowsTaskArea(t *testing.T) {
	t.Setenv("HOME", "/home/example")
	data := projectBoard([]task{
		{UUID: "linear", LinearID: "issue-id", Tags: []string{"personal"}},
		{UUID: "work", Repo: "/home/example/github/work/team/repo"},
		{UUID: "personal", Repo: "/home/example/github/personal/owner/repo"},
		{UUID: "tagged", Repo: "/home/example/github/personal/work-config", Tags: []string{"work"}},
		{UUID: "conflict", Repo: "/home/example/github/work/team/repo", Tags: []string{"work", "personal"}},
		{UUID: "neighbor", Repo: "/home/example/github/workbench/repo"},
		{UUID: "no-repo"},
	}, nil, nil, nil, nil, "test")
	want := map[string]string{
		"linear": "work", "work": "work", "personal": "personal", "tagged": "work",
		"conflict": "unclassified", "neighbor": "unclassified", "no-repo": "unclassified",
	}
	for _, card := range data.Lanes[0].Cards {
		if card.Area != want[card.Task.UUID] {
			t.Errorf("task %s area = %q, want %q", card.Task.UUID, card.Area, want[card.Task.UUID])
		}
	}
}

func TestPullRequestAwaitingReview(t *testing.T) {
	for _, example := range []struct {
		payload string
		want    bool
	}{
		{`{"state":"OPEN","reviewDecision":"REVIEW_REQUIRED"}`, true},
		{`{"state":"OPEN","reviewRequests":[{}]}`, true},
		{`{"state":"OPEN","isDraft":true,"reviewDecision":"REVIEW_REQUIRED"}`, false},
		{`{"state":"MERGED","reviewDecision":"REVIEW_REQUIRED"}`, false},
		{`{"state":"CLOSED","reviewDecision":"REVIEW_REQUIRED"}`, false},
		{`{"state":"OPEN","reviewDecision":"APPROVED","reviewRequests":[{}]}`, false},
		{`{"state":"OPEN","reviewDecision":"CHANGES_REQUESTED","reviewRequests":[{}]}`, false},
		{`{"state":"OPEN","reviewRequests":[]}`, false},
	} {
		var state pullRequestState
		if err := json.Unmarshal([]byte(example.payload), &state); err != nil {
			t.Fatal(err)
		}
		if got := state.awaitingReview(); got != example.want {
			t.Errorf("%s awaiting review = %t, want %t", example.payload, got, example.want)
		}
	}
}
