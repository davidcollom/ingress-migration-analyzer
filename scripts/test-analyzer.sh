#!/bin/bash

# Test script for running the analyzer against the test cluster

set -e

CLUSTER_NAME="ingress-analyzer-test"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"

echo "🧪 Testing Ingress-NGINX Migration Analyzer"

# Exercise dangerous annotations from a local fixture without admitting them.
echo "🔍 Checking high-risk fixture analysis..."
(cd "${REPO_ROOT}" && go test ./pkg/analyze -run '^TestHighRiskIngressFixture$' -count=1)

# Check if test cluster exists
if ! kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
    echo "❌ Test cluster '${CLUSTER_NAME}' not found. Please run:"
    echo "   ${SCRIPT_DIR}/setup-test-cluster.sh"
    exit 1
fi

# Set kubectl context
echo "🎯 Setting kubectl context to test cluster..."
kubectl config use-context "kind-${CLUSTER_NAME}"

# Build the complete command package, including scan and inventory subcommands.
echo "🔨 Building analyzer..."
(cd "${REPO_ROOT}" && go build -o bin/analyzer ./cmd/analyzer)

# Show current cluster state
echo "📊 Current cluster state:"
kubectl version
echo "Ingress controller pods:"
kubectl get pods -n ingress-nginx | grep controller || echo "  No ingress-nginx pods found"
echo "Ingress resources:"
kubectl get ingress -A

echo ""
echo "🔍 Running migration analysis..."
echo "=========================================="

# Use a fresh directory so a stale report cannot satisfy this test.
mkdir -p "${REPO_ROOT}/reports"
REPORT_DIR="$(mktemp -d "${REPO_ROOT}/reports/e2e.XXXXXX")"
"${REPO_ROOT}/bin/analyzer" scan --output "${REPORT_DIR}"

echo ""
echo "=========================================="
echo "✅ Analysis complete!"
echo ""

# Show the generated report
LATEST_REPORT=$(ls -t "${REPORT_DIR}/"migration-report-*.md 2>/dev/null | head -n1)
if [ -n "$LATEST_REPORT" ] && [ -s "$LATEST_REPORT" ]; then
    for ingress in simple-echo api-with-auth legacy-with-deprecated-annotation complex-routing; do
        if ! grep -Fq "$ingress" "$LATEST_REPORT"; then
            echo "❌ Report is missing expected ingress: $ingress"
            exit 1
        fi
    done
    echo "📝 Latest report: $LATEST_REPORT"
    echo ""
    echo "📖 Report preview (first 50 lines):"
    echo "----------------------------------------"
    head -n 50 "$LATEST_REPORT"
    echo "----------------------------------------"
    echo ""
    echo "💡 View the full report with:"
    echo "   cat '$LATEST_REPORT'"
    echo "   code '$LATEST_REPORT'"
else
    echo "❌ No nonempty report found in ${REPORT_DIR}"
    exit 1
fi