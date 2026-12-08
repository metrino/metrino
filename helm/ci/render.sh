#!/usr/bin/env bash
# Renders the chart with its defaults, with example-values.yaml, and with each helm/ci/*-values.yaml, and fails if
# any of them doesn't render, listing which. Catches templates that only work with some parts turned on, like one
# that calls a helper from the Prometheus chart, which Helm doesn't load when prometheus.enabled is false. Run from
# the repo root after `helm dependency build ./helm`, with `just test-helm` or as CI does.
set -uo pipefail

# The identity and sample connector image tags are required, and CI sets them when it publishes the chart. The rules
# file is the sample one compose uses.
render() {
  helm template metrino ./helm -n metrino \
    --set trino.identityImage.tag=ci --set sampleConnectors.image.tag=ci \
    --set-file accessPolicy.rules=opa/rules.rego "$@" > /dev/null
}

failed=()
for values in "" example-values.yaml helm/ci/*-values.yaml; do
  name=${values:-defaults (no values file)}
  if render ${values:+-f "$values"}; then
    echo "ok: $name"
  else
    echo "FAILED: $name"
    failed+=("$name")
  fi
done

if [ ${#failed[@]} -gt 0 ]; then
  echo "The chart didn't render with: ${failed[*]}"
  exit 1
fi
