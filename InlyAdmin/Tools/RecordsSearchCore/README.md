# RecordsSearchCore (test package)

Unit tests for the platform-independent core of Admin's records search (CONCEPT, off by default).
The sources are symlinked from `InlyAdmin/AdminPipeline/RecordsSearch/Core`, so tests run the code the app builds.

    export LD_LIBRARY_PATH=/workspace/hub-domain-switch-notes/lib   # only if the toolchain needs libncurses
    swift test

Practice test (Research's records-qa, 51 questions): runs only when these are set, otherwise it is skipped.

    RECORDS_QA_FILE=/workspace/inly/research/records-qa/test.jsonl \
    RECORDS_QA_ROOT=/workspace/inly \
    RECORDS_QA_OUT=/workspace/admin-records-search/qa-run \
    swift test --filter RecordsQATests

Everything stays on this computer. The run writes a score table with question ids only, never question or answer text.
