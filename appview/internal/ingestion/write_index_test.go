package ingestion

import "testing"

func TestAcceptedVersionOrdering(t *testing.T) {
	cid := "record-a"
	current := sourceVersion{revision: "3aaaaaaaaaaa4", action: "update", cid: &cid, record: []byte(`{"text":"A","number":9007199254740993}`)}
	for _, tc := range []struct {
		name     string
		incoming sourceVersion
		want     sourceVersionDecision
	}{
		{"earlier occurrence", sourceVersion{"3aaaaaaaaaaa2", &cid, "create", current.record}, sourceVersionStale},
		{"reordered keys", sourceVersion{current.revision, &cid, "update", []byte(`{"number":9007199254740993,"text":"A"}`)}, sourceVersionDuplicate},
		{"different integer", sourceVersion{current.revision, &cid, "update", []byte(`{"number":9007199254740992,"text":"A"}`)}, sourceVersionConflict},
		{"deletion", sourceVersion{"3aaaaaaaaaaa5", nil, "delete", nil}, sourceVersionNewer},
	} {
		if got := selectSourceVersion(&current, tc.incoming); got != tc.want {
			t.Errorf("%s: got %v want %v", tc.name, got, tc.want)
		}
	}
	deleted := sourceVersion{"3aaaaaaaaaaa5", nil, "delete", nil}
	if selectSourceVersion(&deleted, current) != sourceVersionStale {
		t.Fatal("stale resurrection")
	}
	current.revision = "3aaaaaaaaaaa6"
	if selectSourceVersion(&deleted, current) != sourceVersionNewer {
		t.Fatal("legitimate recreation rejected")
	}
}

func TestAcceptedVersionOrderingRepeatedCID(t *testing.T) {
	a, b, c := "a", "b", "c"
	a1 := sourceVersion{"3aaaaaaaaaaa2", &a, "create", []byte(`{"value":"a"}`)}
	b2 := sourceVersion{"3aaaaaaaaaaa3", &b, "update", []byte(`{"value":"b"}`)}
	a3 := sourceVersion{"3aaaaaaaaaaa4", &a, "update", a1.record}
	c3 := sourceVersion{a3.revision, &c, "update", []byte(`{"value":"c"}`)}
	tombstone := sourceVersion{"3aaaaaaaaaaa5", nil, "delete", nil}
	recreated := sourceVersion{"3aaaaaaaaaaa6", &a, "create", a1.record}
	var current *sourceVersion
	for i, step := range []struct {
		v    sourceVersion
		want sourceVersionDecision
	}{
		{a1, sourceVersionNewer}, {b2, sourceVersionNewer}, {a3, sourceVersionNewer},
		{a3, sourceVersionDuplicate}, {c3, sourceVersionConflict}, {tombstone, sourceVersionNewer},
		{b2, sourceVersionStale}, {recreated, sourceVersionNewer},
	} {
		got := selectSourceVersion(current, step.v)
		if got != step.want {
			t.Fatalf("step %d got %v want %v", i, got, step.want)
		}
		if got == sourceVersionNewer {
			current = &step.v
		}
	}
}
