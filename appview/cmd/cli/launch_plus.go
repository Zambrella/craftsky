package main

import (
	"context"
	"errors"
	"fmt"

	"github.com/spf13/cobra"

	"social.craftsky/appview/internal/db"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/subscriptions"
)

type launchPlusBackfillRunner func(context.Context, bool) (subscriptions.LaunchPlusBackfillResult, error)

func newLaunchPlusCmd(runBackfill launchPlusBackfillRunner) *cobra.Command {
	command := &cobra.Command{Use: "launch-plus", Short: "Manage the Launch Plus promotion"}
	var apply bool
	backfill := &cobra.Command{
		Use:   "backfill",
		Short: "Preview or queue Launch Plus grants for existing accounts",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			result, err := runBackfill(cmd.Context(), apply)
			if err != nil {
				if result.Candidates != 0 || result.Queued != 0 {
					_, writeErr := fmt.Fprintf(cmd.OutOrStdout(), "Launch Plus backfill incomplete. candidates=%d queued=%d\n", result.Candidates, result.Queued)
					return errors.Join(err, writeErr)
				}
				return err
			}
			if !apply {
				_, err := fmt.Fprintf(cmd.OutOrStdout(), "Launch Plus backfill preview. candidates=%d queued=0\n", result.Candidates)
				return err
			}
			_, err = fmt.Fprintf(cmd.OutOrStdout(), "Launch Plus backfill. candidates=%d queued=%d\n", result.Candidates, result.Queued)
			return err
		},
	}
	backfill.Flags().BoolVar(&apply, "apply", false, "Queue grants for background delivery")
	command.AddCommand(backfill)
	return command
}

func runLaunchPlusBackfill(ctx context.Context, apply bool) (subscriptions.LaunchPlusBackfillResult, error) {
	env, err := parseEnvFlag()
	if err != nil {
		return subscriptions.LaunchPlusBackfillResult{}, observability.WrapError("choose dev or prod for Launch Plus backfill", err)
	}
	config, err := loadCfgLight(env)
	if err != nil {
		return subscriptions.LaunchPlusBackfillResult{}, observability.WrapError("could not load AppView configuration for Launch Plus backfill", err)
	}
	projectID, startsAt := config.RevenueCat.LaunchPlusTarget()
	if projectID == "" || startsAt.IsZero() {
		return subscriptions.LaunchPlusBackfillResult{}, errors.New("configure the Launch Plus offer before running a backfill")
	}
	pool, err := db.Connect(ctx, config.DatabaseURL)
	if err != nil {
		return subscriptions.LaunchPlusBackfillResult{}, observability.WrapError("could not connect to the AppView database for Launch Plus backfill", err)
	}
	defer pool.Close()
	result, err := subscriptions.BackfillLaunchPlus(ctx, pool, projectID, startsAt, apply)
	if apply {
		return result, observability.WrapError("could not queue all Launch Plus grants", err)
	}
	return result, observability.WrapError("could not inspect Launch Plus backfill candidates", err)
}

func init() {
	rootCmd.AddCommand(newLaunchPlusCmd(runLaunchPlusBackfill))
}
