#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
swiftc -parse-as-library -O -o /tmp/inly-age-gate \
  InlyHub/Hub/InlySettingsKey.swift \
  InlyHub/Hub/InlyLocalization.swift \
  InlyHub/Hub/InlyLaunchRules.swift \
  TESTING/unit/InlyAgeGateTests.swift
/tmp/inly-age-gate
