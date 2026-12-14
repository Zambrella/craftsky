package main

import (
	"encoding/json"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/spf13/cobra"

	"social.craftsky/appview/internal/db"
	"social.craftsky/appview/internal/projectcatalog"
)

func init() {
	rootCmd.AddCommand(&cobra.Command{
		Use:   "project-cross-stitch-inventory",
		Short: "Count legacy Cross-stitch candidates among indexed project posts",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			ctx := cmd.Context()
			env, err := parseEnvFlag()
			if err != nil {
				return err
			}
			cfg, err := loadCfgLight(env)
			if err != nil {
				return err
			}
			pool, err := db.Connect(ctx, cfg.DatabaseURL)
			if err != nil {
				return err
			}
			defer pool.Close()
			tx, err := pool.BeginTx(ctx, pgx.TxOptions{AccessMode: pgx.ReadOnly})
			if err != nil {
				return err
			}
			defer func() { _ = tx.Rollback(ctx) }()
			rows, err := tx.Query(ctx, `SELECT raw_project FROM craftsky_project_posts WHERE details_type=$1`, projectcatalog.LegacyEmbroideryDetails)
			if err != nil {
				return err
			}
			var matches, needsReview int
			var project json.RawMessage
			_, err = pgx.ForEachRow(rows, []any{&project}, func() error {
				switch projectcatalog.LegacyCrossStitch(project) {
				case projectcatalog.LegacyCrossStitchMatch:
					matches++
				case projectcatalog.LegacyCrossStitchNeedsReview:
					needsReview++
				}
				return nil
			})
			if err != nil {
				return err
			}
			_, err = fmt.Fprintf(cmd.OutOrStdout(), "Indexed legacy Cross-stitch project posts: %d matching, %d need review\n", matches, needsReview)
			return err
		},
	})
}
