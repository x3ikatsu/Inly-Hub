#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
swiftc -parse-as-library -O -o /tmp/inly-data-erase \
  InlyHub/Hub/InlySettingsKey.swift \
  InlyHub/Hub/InlyLocalization.swift \
  InlyHub/Hub/InlyDataErase.swift \
  InlyHub/Hub/InlyOutboundLog.swift \
  TESTING/unit/InlyDataEraseTests.swift
/tmp/inly-data-erase
swiftc -parse-as-library -O -D INLY_WIPE_HARNESS -o /tmp/inly-local-wipe \
  InlyHub/Hub/InlySettingsKey.swift \
  InlyHub/Hub/InlyLocalization.swift \
  InlyHub/Hub/InlyDataErase.swift \
  InlyHub/Hub/InlyOutboundLog.swift \
  InlyHub/Hub/InlyLocalWipe.swift \
  TESTING/unit/InlyWipeHarnessTests.swift
/tmp/inly-local-wipe
