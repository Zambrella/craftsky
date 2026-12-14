package projectcatalog

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestLegacyCrossStitchClassification(t *testing.T) {
	for _, test := range []struct {
		name, common, detailValues string
		want                       LegacyCrossStitchStatus
	}{
		{"flat token wins", `"craftType":"social.craftsky.feed.defs#embroidery"`, `"style":"social.craftsky.project.embroidery.defs#crossStitch","methods":[{"method":"hand","styles":[{"style":"needlepoint"}]}]`, LegacyCrossStitchMatch},
		{"flat other wins", `"craftType":"embroidery"`, `"style":"needlepoint","methods":[{"method":"hand","styles":[{"style":"crossStitch"}]}]`, NotLegacyCrossStitch},
		{"grouped aliases", `"craftType":" Embroidery "`, `"methods":[{"method":"hand","styles":[{"style":" Cross Stitch "}]},{"method":"machine","styles":[{"style":"cross-stitch"}]}]`, LegacyCrossStitchMatch},
		{"mixed grouped", `"craftType":"embroidery"`, `"methods":[{"method":"hand","styles":[{"style":"crossStitch"},{"style":"needlepoint"}]}]`, LegacyCrossStitchNeedsReview},
		{"method only", `"craftType":"embroidery"`, `"method":"hand"`, NotLegacyCrossStitch},
		{"other primary", `"craftType":"sewing"`, `"style":"crossStitch"`, NotLegacyCrossStitch},
		{"annotated duplicate", `"craftType":"embroidery","additionalCrafts":[{"craftType":"cross-stitch","note":"retain"}]`, `"style":"crossStitch"`, LegacyCrossStitchNeedsReview},
	} {
		t.Run(test.name, func(t *testing.T) {
			raw := json.RawMessage(`{"common":{` + test.common + `},"details":{"$type":"` + LegacyEmbroideryDetails + `",` + test.detailValues + `}}`)
			if got := LegacyCrossStitch(raw); got != test.want {
				t.Fatalf("legacy classification = %d, want %d", got, test.want)
			}
			promoted, err := PromoteLegacyCrossStitch(raw)
			if err != nil {
				t.Fatal(err)
			}
			if test.want == LegacyCrossStitchMatch {
				if !strings.Contains(string(promoted), `"craftType":"`+CrossStitchCraft+`"`) || !strings.Contains(string(promoted), `"legacyEmbroidery":`) {
					t.Errorf("unexpected projected project: %s", promoted)
				}
			} else if string(promoted) != string(raw) {
				t.Errorf("unmatched source changed: %s", promoted)
			}
		})
	}
}
