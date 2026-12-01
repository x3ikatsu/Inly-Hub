#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
swiftc -parse-as-library -O -o /tmp/inly-your-sessions \
  InlyHub/Hub/InlySettingsKey.swift \
  InlyHub/Hub/InlyYourSessionsFacts.swift \
  InlyHub/Hub/InlyPasskeyBinding.swift \
  TESTING/unit/InlyYourSessionsTests.swift
/tmp/inly-your-sessions
