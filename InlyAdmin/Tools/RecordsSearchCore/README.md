# RecordsSearchCore (test package)

Unit tests for the platform-independent core of Admin's records search (CONCEPT, off by default).
The sources are symlinked from `InlyAdmin/AdminPipeline/RecordsSearch/Core`, so tests run the code the app builds.

    export LD_LIBRARY_PATH=/workspace/hub-domain-switch-notes/lib   # only if the toolchain needs libncurses
    swift test

Practice test (51 questions): by default runs the bundled synthetic fixture in Tests/RecordsCoreTests/Fixtures/records-qa-synthetic
(made-up garden, bakery, library and ferry notes; no real records), so it always runs and never skips. To run Research's
records-qa instead, set these:

    RECORDS_QA_FILE=/workspace/inly/research/records-qa/test.jsonl \
    RECORDS_QA_ROOT=/workspace/inly \
    RECORDS_QA_OUT=/workspace/admin-records-search/qa-run \
    swift test --filter RecordsQATests

Everything stays on this computer. The run writes a score table with question ids only, never question or answer text.
