package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"time"

	"github.com/spf13/cobra"

	"social.craftsky/appview/internal/tap"
)

var tapCmd = &cobra.Command{
	Use:   "tap",
	Short: "Tap consumer operations",
}

var tapStatusCmd = &cobra.Command{
	Use:   "status",
	Short: "Print Tap consumer status from the running appview",
	Run: func(cmd *cobra.Command, args []string) {
		url := os.Getenv("APPVIEW_URL")
		if url == "" {
			url = "http://localhost:8080"
		}
		tapBaseURL := ""
		if tapWSURL := os.Getenv("TAP_WS_URL"); tapWSURL != "" {
			tapBaseURL, _ = tapHTTPBaseURL(tapWSURL)
		}
		os.Exit(tapStatus(url, tapBaseURL, cmd.OutOrStdout()))
	},
}

func init() {
	tapCmd.AddCommand(tapStatusCmd)
}

type healthTap struct {
	Telemetry        *tap.Telemetry `json:"telemetry"`
	Connected        bool           `json:"connected"`
	LastEventAt      string         `json:"last_event_at"`
	ReconnectAttempt int            `json:"reconnect_attempt"`
	LastError        string         `json:"last_error"`
}

type healthDoc struct {
	Tap healthTap `json:"tap"`
}

type tapCursorDoc struct {
	Firehose int64 `json:"firehose"`
}

func tapProgress(status string) string {
	switch status {
	case "progressing", "lagging", "stalled":
		return status
	default:
		return "unknown"
	}
}

func tapRelayLag(seconds *float64) string {
	if seconds == nil {
		return "unknown"
	}
	return fmt.Sprintf("%.1fs", *seconds)
}

// tapStatus fetches /healthz and prints the tap block. Returns the shell
// exit code: 0 healthy, 1 disconnected or unhealthy, 2 transport/parse error.
func tapStatus(baseURL, tapBaseURL string, out io.Writer) int {
	if out == nil {
		out = os.Stdout
	}
	client := http.Client{Timeout: 5 * time.Second}
	resp, err := client.Get(baseURL + "/healthz")
	if err != nil {
		fmt.Fprintf(out, "transport error: %v\n", err)
		return 2
	}
	defer resp.Body.Close()
	// Non-2xx from /healthz is a transport-level problem (wrong URL,
	// proxy in the way). Don't let a body that happens to decode into
	// healthDoc mask the real failure as "disconnected".
	if resp.StatusCode/100 != 2 {
		fmt.Fprintf(out, "http %d from %s/healthz\n", resp.StatusCode, baseURL)
		return 2
	}
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		fmt.Fprintf(out, "read error: %v\n", err)
		return 2
	}
	var doc healthDoc
	if err := json.Unmarshal(body, &doc); err != nil {
		fmt.Fprintf(out, "parse error: %v\n", err)
		return 2
	}

	fmt.Fprintf(out, "connected:         %t\n", doc.Tap.Connected)
	fmt.Fprintf(out, "last_event_at:     %s%s\n", doc.Tap.LastEventAt, relSuffix(doc.Tap.LastEventAt))
	if tapBaseURL != "" {
		cursor, err := tapFirehoseCursor(&client, tapBaseURL)
		if err != nil {
			fmt.Fprintf(out, "firehose_cursor:   unavailable (%v)\n", err)
		} else {
			fmt.Fprintf(out, "firehose_cursor:   %d\n", cursor)
		}
	}
	fmt.Fprintf(out, "reconnect_attempt: %d\n", doc.Tap.ReconnectAttempt)
	if doc.Tap.LastError != "" {
		fmt.Fprintf(out, "last_error:        %s\n", doc.Tap.LastError)
	}

	// The global cursor can progress even when no tracked member is active.
	if telemetry := doc.Tap.Telemetry; telemetry != nil {
		progress := tapProgress(telemetry.Status)
		fmt.Fprintf(out, "progress:          %s\n", progress)
		fmt.Fprintf(out, "relay_lag:         %s\n", tapRelayLag(telemetry.RelayLagSeconds))
		if doc.Tap.Connected && progress == "progressing" {
			return 0
		}
		return 1
	}
	if doc.Tap.Connected && doc.Tap.LastEventAt != "" {
		return 0
	}
	if doc.Tap.Connected {
		fmt.Fprintln(out, "warning: connected but no Tap events received since AppView started")
	}
	return 1
}

func tapFirehoseCursor(client *http.Client, tapBaseURL string) (int64, error) {
	resp, err := client.Get(tapBaseURL + "/stats/cursors")
	if err != nil {
		return 0, err
	}
	defer resp.Body.Close()
	if resp.StatusCode/100 != 2 {
		return 0, fmt.Errorf("http %d", resp.StatusCode)
	}
	var doc tapCursorDoc
	if err := json.NewDecoder(resp.Body).Decode(&doc); err != nil {
		return 0, err
	}
	return doc.Firehose, nil
}

func relSuffix(ts string) string {
	if ts == "" {
		return ""
	}
	t, err := time.Parse(time.RFC3339, ts)
	if err != nil {
		return ""
	}
	return fmt.Sprintf(" (%s ago)", time.Since(t).Round(time.Second))
}
