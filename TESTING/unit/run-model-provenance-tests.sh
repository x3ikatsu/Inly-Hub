#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
swiftc -parse-as-library -O -o /tmp/inly-model-provenance \
  InlyHub/OnDeviceModel/InlySIModelProvenance.swift \
  InlyHub/OnDeviceModel/InlySIGraniteDense.swift \
  TESTING/unit/InlySIModelProvenanceTests.swift
/tmp/inly-model-provenance
