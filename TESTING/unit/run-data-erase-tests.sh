#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
swiftc -parse-as-library -O -o /tmp/inly-data-erase \
  InlyHub/Hub/InlyDataErase.swift \
  InlyHub/Hub/InlyOutboundLog.swift \
  TESTING/unit/InlyDataEraseTests.swift
/tmp/inly-data-erase
