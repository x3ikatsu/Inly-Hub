#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
swiftc -parse-as-library -O -o /tmp/inly-privacy-claims \
  InlyHub/Hub/Backup/InlyBackupCrypto.swift \
  TESTING/unit/InlyPrivacyClaimsTests.swift
/tmp/inly-privacy-claims
