package analyze

import (
	"os"
	"strings"
	"testing"

	"ingress-migration-analyzer/internal/models"

	networkingv1 "k8s.io/api/networking/v1"
	"sigs.k8s.io/yaml"
)

// Snippet analysis must remain covered even when admission rejects the fixture.
func TestHighRiskIngressFixture(t *testing.T) {
	data, err := os.ReadFile("../../testdata/high-risk-ingress.yaml")
	if err != nil {
		t.Fatal(err)
	}
	var ingress networkingv1.Ingress
	if err := yaml.UnmarshalStrict(data, &ingress); err != nil {
		t.Fatal(err)
	}
	resource := models.IngressResource{
		Name:        ingress.Name,
		Namespace:   ingress.Namespace,
		Annotations: ingress.Annotations,
	}
	analyzer := &Analyzer{}
	analysis := analyzer.analyzeIngress(resource)
	if analysis.RiskLevel != models.RiskHigh {
		t.Fatalf("snippet fixture risk = %s, want %s", analysis.RiskLevel, models.RiskHigh)
	}
	for _, pattern := range []string{
		"nginx.ingress.kubernetes.io/server-snippet",
		"nginx.ingress.kubernetes.io/configuration-snippet",
	} {
		if ingress.Annotations[pattern] == "" {
			t.Fatalf("fixture is missing %s", pattern)
		}
		matched := false
		for _, rule := range analysis.MatchedRules {
			if rule.Pattern != pattern {
				continue
			}
			matched = true
			if rule.RiskLevel != models.RiskHigh {
				t.Errorf("%s risk = %s, want %s", pattern, rule.RiskLevel, models.RiskHigh)
			}
			if !strings.Contains(strings.Join(analysis.Warnings, "\n"), rule.Name) {
				t.Errorf("no migration warning for %s", pattern)
			}
		}
		if !matched {
			t.Errorf("no analysis rule matched %s", pattern)
		}
		delete(resource.Annotations, pattern)
	}
	// The ordinary body-size annotation still needs manual review without snippets.
	if got := analyzer.analyzeIngress(resource).RiskLevel; got != models.RiskManual {
		t.Fatalf("body-size control risk = %s, want %s", got, models.RiskManual)
	}
}
