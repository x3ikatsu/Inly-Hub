#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
swiftc -parse-as-library -O -D INLY_EVAL -o /tmp/inly-zoey-self \
  InlyHub/Hub/CompanionCrisis.swift \
  InlyHub/Hub/CompanionRacism.swift \
  InlyHub/Hub/CompanionUntrusted.swift \
  InlyHub/Hub/CompanionTaskState.swift \
  InlyHub/Hub/CompanionToolPolicy.swift \
  InlyHub/Hub/CompanionPractical.swift \
  InlyHub/Hub/CompanionTravel.swift \
  InlyHub/Hub/CompanionCalmMap.swift \
  InlyHub/Hub/MoodPoem.swift \
  InlyHub/Hub/MemoryNoteRules.swift \
  InlyHub/Hub/CalmWhisperScript.swift \
  InlyHub/Hub/InlySIVoiceKnowledge.swift \
  InlyHub/Hub/BugWatchEngine.swift \
  InlyHub/Hub/CompanionRules.swift \
  TESTING/unit/ZoeySelfTests.swift
/tmp/inly-zoey-self
