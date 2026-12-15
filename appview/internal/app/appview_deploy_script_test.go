package app

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

func TestAppViewDeployScriptDeploysExactTaggedCommit(t *testing.T) {
	repo, _, releaseScript := newReleaseTestRepo(t)
	notes := writeNotes(t, "- Ready for production.\n")
	runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", notes)
	runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
	commit := runGit(t, repo, "rev-parse", "HEAD")
	deployScript := repositoryScript(t, "appview-deploy")
	binDir := fakeRenderCurl(t, "live", commit)

	output, err := runDeploy(repo, deployScript, binDir, strings.NewReader("y\n"), commit)
	if err != nil {
		t.Fatalf("deploy: %v\n%s", err, output)
	}
	for _, expected := range []string{
		"AppView deployment succeeded.",
		"OAuth publication verified",
		"OAuth metadata verified",
		"Tag: prod-v1.0.4",
		"Commit: " + commit,
		"Render deploy: dep-test",
	} {
		if !strings.Contains(output, expected) {
			t.Fatalf("deploy output = %q, want %q", output, expected)
		}
	}
}

func TestAppViewDeployScriptRejectsRenderCommitMismatch(t *testing.T) {
	repo, _, releaseScript := newReleaseTestRepo(t)
	notes := writeNotes(t, "- Ready for production.\n")
	runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", notes)
	runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
	commit := runGit(t, repo, "rev-parse", "HEAD")
	deployScript := repositoryScript(t, "appview-deploy")
	binDir := fakeRenderCurl(t, "live", strings.Repeat("a", 40))

	output, err := runDeploy(repo, deployScript, binDir, strings.NewReader("y\n"), commit)
	if err == nil || !strings.Contains(output, "resolved to commit") {
		t.Fatalf("deploy error = %v, output = %q", err, output)
	}
}

func TestAppViewDeployScriptRejectsFailedDeploy(t *testing.T) {
	repo, _, releaseScript := newReleaseTestRepo(t)
	notes := writeNotes(t, "- Ready for production.\n")
	runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", notes)
	runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
	commit := runGit(t, repo, "rev-parse", "HEAD")
	deployScript := repositoryScript(t, "appview-deploy")
	binDir := fakeRenderCurl(t, "build_failed", commit)

	output, err := runDeploy(repo, deployScript, binDir, strings.NewReader("y\n"), commit)
	if err == nil || !strings.Contains(output, "ended with status build_failed") {
		t.Fatalf("deploy error = %v, output = %q", err, output)
	}
}

func TestAppViewDeployScriptRejectsUnhealthyAppView(t *testing.T) {
	repo, _, releaseScript := newReleaseTestRepo(t)
	notes := writeNotes(t, "- Ready for production.\n")
	runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", notes)
	runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
	commit := runGit(t, repo, "rev-parse", "HEAD")
	deployScript := repositoryScript(t, "appview-deploy")
	binDir := fakeRenderCurl(t, "live", commit)
	if err := os.WriteFile(filepath.Join(binDir, "health"), []byte(`{"db":"error","tap":{"connected":false,"last_event_at":""}}`), 0o600); err != nil {
		t.Fatal(err)
	}

	output, err := runDeploy(repo, deployScript, binDir, strings.NewReader("y\n"), commit)
	if err == nil || !strings.Contains(output, "did not reach full production health") {
		t.Fatalf("deploy error = %v, output = %q", err, output)
	}
}

func TestAppViewDeployScriptUsesSemanticHealth(t *testing.T) {
	for _, test := range []struct {
		name   string
		health string
		ready  bool
	}{
		{"quiet progressing feed", `{"status":"ok","db":"ok","tap":{"connected":true,"last_event_at":"2020-01-01T00:00:00Z","telemetry":{"status":"progressing"}}}`, true},
		{"progressing before first member event", `{"status":"ok","db":"ok","tap":{"connected":true,"last_event_at":"","telemetry":{"status":"progressing"}}}`, true},
		{"stalled cursor", `{"status":"degraded","db":"ok","tap":{"connected":true,"last_event_at":"","telemetry":{"status":"stalled"}}}`, false},
		{"moving but lagging", `{"status":"degraded","db":"ok","tap":{"connected":true,"telemetry":{"status":"lagging","relayLagSeconds":481}}}`, false},
		{"unknown cursor", `{"status":"degraded","db":"ok","tap":{"connected":true,"last_event_at":"","telemetry":{"status":"unknown"}}}`, false},
		{"missing status", `{"db":"ok","tap":{"connected":true,"last_event_at":""}}`, false},
		{"disconnected", `{"status":"ok","db":"ok","tap":{"connected":false}}`, false},
		{"database unavailable", `{"status":"ok","db":"error","tap":{"connected":true}}`, false},
	} {
		t.Run(test.name, func(t *testing.T) {
			repo, _, releaseScript := newReleaseTestRepo(t)
			runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", writeNotes(t, "- Ready for beta.\n"))
			runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
			commit := runGit(t, repo, "rev-parse", "HEAD")
			binDir := fakeRenderCurl(t, "live", commit)
			if err := os.WriteFile(filepath.Join(binDir, "health"), []byte(test.health), 0o600); err != nil {
				t.Fatal(err)
			}
			output, err := runDeploy(repo, repositoryScript(t, "appview-deploy"), binDir, strings.NewReader("y\n"), commit)
			if (err == nil) != test.ready {
				t.Fatalf("ready=%t, deploy error=%v\n%s", test.ready, err, output)
			}
		})
	}
}

func TestAppViewDeployScriptRetriesTransientPublic502(t *testing.T) {
	repo, _, releaseScript := newReleaseTestRepo(t)
	notes := writeNotes(t, "- Ready for production.\n")
	runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", notes)
	runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
	commit := runGit(t, repo, "rev-parse", "HEAD")
	binDir := fakeRenderCurl(t, "live", commit)
	if err := os.WriteFile(filepath.Join(binDir, "fail-health-count"), []byte("1\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	output, err := runDeployWithHealthAttempts(repo, repositoryScript(t, "appview-deploy"), binDir, strings.NewReader("y\n"), commit, "2")
	if err != nil || !strings.Contains(output, "AppView deployment succeeded.") {
		t.Fatalf("deploy after transient 502: err=%v output=%s", err, output)
	}
}

func TestAppViewDeployScriptBoundsPersistentPublic502(t *testing.T) {
	repo, _, releaseScript := newReleaseTestRepo(t)
	notes := writeNotes(t, "- Ready for production.\n")
	runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", notes)
	runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
	commit := runGit(t, repo, "rev-parse", "HEAD")
	binDir := fakeRenderCurl(t, "live", commit)
	if err := os.WriteFile(filepath.Join(binDir, "fail-health-count"), []byte("2\n"), 0o600); err != nil {
		t.Fatal(err)
	}

	output, err := runDeployWithHealthAttempts(repo, repositoryScript(t, "appview-deploy"), binDir, strings.NewReader("y\n"), commit, "2")
	if err == nil || !strings.Contains(output, "did not reach full production health after 2 polls") {
		t.Fatalf("deploy with persistent 502: err=%v output=%s", err, output)
	}
}

func repositoryScript(t *testing.T, name string) string {
	t.Helper()
	repositoryRoot := filepath.Clean(filepath.Join("..", "..", ".."))
	path, err := filepath.Abs(filepath.Join(repositoryRoot, "scripts", name))
	if err != nil {
		t.Fatal(err)
	}
	return path
}

func fakeRenderCurl(t *testing.T, status, deployedCommit string) string {
	t.Helper()
	binDir := t.TempDir()
	// Mock the permission verifier separately from Render/public health.
	// Its Python tests exercise real publication/metadata parsing.
	verifier := `#!/bin/sh
case "$1" in */oauth-permissions-check) ;; *) exit 1 ;; esac
[ "$2" = --release ] && [ "$3" = "$EXPECTED_COMMIT" ] || exit 1
phase=metadata
[ "$4" != --publication-only ] || phase=publication
fail_file="$(dirname "$0")/oauth-check-fail-phase"
if [ -f "$fail_file" ] && [ "$(cat "$fail_file")" = "$phase" ]; then
  printf 'OAuth %s verification rejected\n' "$phase" >&2
  exit 1
fi
printf 'OAuth %s verified\n' "$phase"
`
	if err := os.WriteFile(filepath.Join(binDir, "python3"), []byte(verifier), 0o755); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(binDir, "curl")
	script := `#!/bin/sh
method=GET
data=
auth=false
while [ "$#" -gt 0 ]; do
  case "$1" in
    --request) shift; method=$1 ;;
    --data) shift; data=$1 ;;
    --header)
      shift
      [ "$1" != "Authorization: Bearer test-token" ] || auth=true
      ;;
    *) url=$1 ;;
  esac
  shift
done
case "$url" in
  */services/*/deploys)
    [ "$method" = POST ] || { printf 'deploy request was not POST\n' >&2; exit 1; }
    [ "$auth" = true ] || { printf 'deploy request omitted authorization\n' >&2; exit 1; }
    printf '%s' "$data" | jq --exit-status --arg commit "$EXPECTED_COMMIT" '.commitId == $commit and .clearCache == "do_not_clear"' >/dev/null || {
      printf 'deploy request body did not select expected commit\n' >&2
      exit 1
    }
    printf '%s\n' '{"id":"dep-test"}'
    ;;
  */services/*/deploys/dep-test) printf '{"status":"%s","commit":{"id":"%s"}}\n' "$FAKE_RENDER_STATUS" "$FAKE_RENDER_COMMIT" ;;
  */health)
    count_file="$(dirname "$0")/fail-health-count"
    if [ -f "$count_file" ]; then
      IFS= read -r count < "$count_file"
      if [ "$count" -gt 0 ]; then
        printf '%s\n' "$((count - 1))" > "$count_file"
        printf 'curl: (56) The requested URL returned error: 502\n' >&2
        exit 56
      fi
    fi
    printf '%s\n' '{"status":"ok"}' ;;
  */healthz) printf '%s\n' "$FAKE_RENDER_HEALTH" ;;
  *) printf 'unexpected URL: %s\n' "$url" >&2; exit 1 ;;
esac
`
	if err := os.WriteFile(path, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(binDir, "status"), []byte(status+"\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(binDir, "commit"), []byte(deployedCommit+"\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(binDir, "health"), []byte(`{"status":"ok","db":"ok","tap":{"connected":true,"last_event_at":"","telemetry":{"status":"progressing"}}}`), 0o600); err != nil {
		t.Fatal(err)
	}
	return binDir
}

func runDeploy(repo, script, binDir string, stdin *strings.Reader, expectedCommit string) (string, error) {
	return runDeployWithHealthAttempts(repo, script, binDir, stdin, expectedCommit, "1")
}

func runDeployWithHealthAttempts(repo, script, binDir string, stdin *strings.Reader, expectedCommit, healthAttempts string) (string, error) {
	status, _ := os.ReadFile(filepath.Join(binDir, "status"))
	commit, _ := os.ReadFile(filepath.Join(binDir, "commit"))
	health, _ := os.ReadFile(filepath.Join(binDir, "health"))
	command := exec.Command("/bin/bash", script, "prod-v1.0.4")
	command.Dir = repo
	command.Stdin = stdin
	command.Env = append(os.Environ(),
		"PATH="+binDir+string(os.PathListSeparator)+os.Getenv("PATH"),
		"RENDER_API_KEY=test-token",
		"RENDER_SERVICE_ID=srv-test",
		"RENDER_API_BASE=https://render.invalid/v1",
		"APPVIEW_PUBLIC_ORIGIN=https://appview.invalid",
		"RENDER_DEPLOY_POLL_ATTEMPTS=1",
		"APPVIEW_HEALTH_ATTEMPTS="+healthAttempts,
		"RENDER_DEPLOY_POLL_SLEEP_SECONDS=0",
		"APPVIEW_HEALTH_SLEEP_SECONDS=0",
		"FAKE_RENDER_STATUS="+strings.TrimSpace(string(status)),
		"FAKE_RENDER_COMMIT="+strings.TrimSpace(string(commit)),
		"FAKE_RENDER_HEALTH="+strings.TrimSpace(string(health)),
		"EXPECTED_COMMIT="+expectedCommit,
	)
	output, err := command.CombinedOutput()
	return string(output), err
}

func TestAppViewDeployScriptRejectsUnverifiedOAuthPermissions(t *testing.T) {
	for _, phase := range []string{"publication", "metadata"} {
		t.Run(phase, func(t *testing.T) {
			repo, _, releaseScript := newReleaseTestRepo(t)
			notes := writeNotes(t, "- Ready for production.\n")
			runRelease(t, repo, releaseScript, nil, "create", "appview", "--version", "1.0.4", "--notes", notes)
			runRelease(t, repo, releaseScript, strings.NewReader("y\n"), "push", "appview", "prod-v1.0.4")
			commit := runGit(t, repo, "rev-parse", "HEAD")
			binDir := fakeRenderCurl(t, "live", commit)
			if err := os.WriteFile(filepath.Join(binDir, "oauth-check-fail-phase"), []byte(phase), 0o600); err != nil {
				t.Fatal(err)
			}
			output, err := runDeploy(repo, repositoryScript(t, "appview-deploy"), binDir, strings.NewReader("y\n"), commit)
			if err == nil || !strings.Contains(output, "OAuth "+phase+" verification rejected") || strings.Contains(output, "deployment succeeded") {
				t.Fatalf("unverified OAuth deploy: %v %s", err, output)
			}
			if phase == "publication" && strings.Contains(output, "Triggered Render deploy") {
				t.Fatal("deployed before permission publication passed")
			}
		})
	}
}
