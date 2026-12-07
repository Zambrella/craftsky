package revenuecat

import (
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestClientValidatesActivePlusInConfiguredProject(t *testing.T) {
	const projectID, entitlementID = "proj-test", "entl-test"
	for _, test := range []struct {
		name, state, project, id, lookup string
		wantValid                        bool
	}{
		{name: "active Plus", state: "active", project: projectID, id: entitlementID, lookup: "plus", wantValid: true},
		{name: "Business", state: "active", project: projectID, id: entitlementID, lookup: "business"},
		{name: "archived", state: "archived", project: projectID, id: entitlementID, lookup: "plus"},
		{name: "other project", state: "active", project: "other-project", id: entitlementID, lookup: "plus"},
		{name: "other entitlement", state: "active", project: projectID, id: "entl-other", lookup: "plus"},
	} {
		t.Run(test.name, func(t *testing.T) {
			client, err := NewClient(ClientConfig{
				BaseURL: "https://provider.invalid/v2", APIKey: "private-api-key", ProjectID: projectID,
			}, &http.Client{Transport: diagnosticRoundTrip(func(request *http.Request) (*http.Response, error) {
				if request.Method != http.MethodGet || request.URL.Path != "/v2/projects/"+projectID+"/entitlements/"+entitlementID {
					t.Fatalf("unexpected entitlement endpoint: %s %s", request.Method, request.URL.Path)
				}
				body := fmt.Sprintf(`{"object":"entitlement","id":%q,"project_id":%q,"state":%q,"lookup_key":%q}`,
					test.id, test.project, test.state, test.lookup)
				return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(body))}, nil
			})})
			if err != nil {
				t.Fatal(err)
			}
			if err := client.ValidateLaunchPlusEntitlement(t.Context(), entitlementID); (err == nil) != test.wantValid {
				t.Fatalf("validation result = %v, want valid=%t", err, test.wantValid)
			}
		})
	}
}

func TestClientGrantsPromotionalEntitlement(t *testing.T) {
	customerID := uuid.MustParse("10000000-0000-4000-8000-000000000001")
	const (
		projectID     = "private-project"
		apiKey        = "private-api-key"
		entitlementID = "entl-private-plus"
		responseBody  = "private-response-body"
		expiryMillis  = 1811840523456
	)
	expiresAt := time.UnixMilli(expiryMillis)
	transportFailure := errors.New("private-transport-cause")
	for _, test := range []struct {
		name   string
		status int
		cause  error
	}{
		{name: "created", status: http.StatusCreated},
		{name: "undocumented success", status: http.StatusOK},
		{name: "conflict", status: http.StatusConflict},
		{name: "rate limited", status: http.StatusTooManyRequests},
		{name: "transport failure", cause: transportFailure},
	} {
		t.Run(test.name, func(t *testing.T) {
			client, err := NewClient(ClientConfig{
				BaseURL: "https://provider.invalid/v2", APIKey: apiKey, ProjectID: projectID,
			}, &http.Client{Transport: diagnosticRoundTrip(func(request *http.Request) (*http.Response, error) {
				wantPath := "/v2/projects/" + projectID + "/customers/" + customerID.String() + "/actions/grant_entitlement"
				if request.Method != http.MethodPost || request.URL.Path != wantPath || request.URL.RawQuery != "" {
					t.Fatalf("unexpected grant endpoint: %s %s", request.Method, request.URL)
				}
				if request.Header.Get("Authorization") != "Bearer "+apiKey ||
					request.Header.Get("Content-Type") != "application/json" || request.Header.Get("Accept") != "application/json" {
					t.Fatal("missing authenticated JSON request headers")
				}
				body, err := io.ReadAll(request.Body)
				if err != nil {
					t.Fatal(err)
				}
				if string(body) != `{"entitlement_id":"entl-private-plus","expires_at":1811840523456}` {
					t.Fatalf("incorrect grant payload: %s", body)
				}
				if test.cause != nil {
					return nil, test.cause
				}
				return &http.Response{
					StatusCode: test.status, Body: io.NopCloser(strings.NewReader(responseBody)),
				}, nil
			})})
			if err != nil {
				t.Fatal(err)
			}
			err = client.GrantPromotionalEntitlement(t.Context(), customerID, entitlementID, expiresAt)
			if test.status == http.StatusCreated {
				if err != nil {
					t.Fatal(err)
				}
				return
			}
			var failure *ProviderError
			if !errors.As(err, &failure) || failure.StatusCode() != test.status {
				t.Fatalf("grant failure lost the provider status: %v", err)
			}
			if test.cause != nil && !errors.Is(err, test.cause) {
				t.Fatal("grant failure lost the original transport cause")
			}
			for _, private := range []string{projectID, apiKey, entitlementID, customerID.String(), responseBody, transportFailure.Error()} {
				if strings.Contains(err.Error(), private) {
					t.Fatal("grant failure exposed private provider data")
				}
			}
		})
	}
}
