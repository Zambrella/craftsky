package main

import (
	"bytes"
	"context"
	"errors"
	"strings"
	"testing"

	"social.craftsky/appview/internal/subscriptions"
)

func TestLaunchPlusBackfillPreviewsByDefaultAndReportsCommittedWork(t *testing.T) {
	queueErr := errors.New("queue failed")
	for _, test := range []struct {
		name   string
		args   []string
		apply  bool
		result subscriptions.LaunchPlusBackfillResult
		err    error
		want   string
	}{
		{
			name: "preview", args: []string{"backfill"},
			result: subscriptions.LaunchPlusBackfillResult{Candidates: 4},
			want:   "Launch Plus backfill preview. candidates=4 queued=0\n",
		},
		{
			name: "apply", args: []string{"backfill", "--apply"}, apply: true,
			result: subscriptions.LaunchPlusBackfillResult{Candidates: 4, Queued: 4},
			want:   "Launch Plus backfill. candidates=4 queued=4\n",
		},
		{
			name: "incomplete apply", args: []string{"backfill", "--apply"}, apply: true,
			result: subscriptions.LaunchPlusBackfillResult{Candidates: 4, Queued: 2}, err: queueErr,
			want: "Launch Plus backfill incomplete. candidates=4 queued=2\n",
		},
	} {
		t.Run(test.name, func(t *testing.T) {
			var output bytes.Buffer
			called := false
			cmd := newLaunchPlusCmd(func(_ context.Context, apply bool) (subscriptions.LaunchPlusBackfillResult, error) {
				called = true
				if apply != test.apply {
					t.Fatalf("run apply = %t, want %t", apply, test.apply)
				}
				return test.result, test.err
			})
			cmd.SilenceUsage = true
			cmd.SilenceErrors = true
			cmd.SetArgs(test.args)
			cmd.SetOut(&output)
			if err := cmd.Execute(); !called || !errors.Is(err, test.err) {
				t.Fatalf("backfill called=%t err=%v, want %v", called, err, test.err)
			}
			if got := output.String(); got != test.want {
				t.Fatalf("output = %q, want %q", got, test.want)
			}
		})
	}
}

func TestLaunchPlusBackfillRejectsPositionalArguments(t *testing.T) {
	command := newLaunchPlusCmd(func(context.Context, bool) (subscriptions.LaunchPlusBackfillResult, error) {
		t.Fatal("unexpected backfill call")
		return subscriptions.LaunchPlusBackfillResult{}, nil
	})
	command.SilenceUsage = true
	command.SilenceErrors = true
	command.SetArgs([]string{"backfill", "unexpected", "--apply"})
	if err := command.Execute(); err == nil || !strings.Contains(err.Error(), "unknown command") {
		t.Fatalf("backfill accepted unexpected arguments: %v", err)
	}
}
