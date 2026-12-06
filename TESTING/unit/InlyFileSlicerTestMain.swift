// Runs the XCTest suites for the file slicer inside the iPhone simulator (simctl spawn), without an Xcode test target.
import Foundation
import XCTest

@main
nonisolated struct InlyFileSlicerTestMain {
    static func main() {
        let suite = XCTestSuite(name: "InlyFileSlicer")
        suite.addTest(XCTestSuite(forTestCaseClass: InlyLocalFileSlicerTests.self))
        suite.addTest(XCTestSuite(forTestCaseClass: InlyHubFileToolsTests.self))
        suite.run()
        let r = suite.testRun!
        print("RESULT executed=\(r.executionCount) failures=\(r.totalFailureCount) skipped=\(r.skipCount)")
        exit(r.hasSucceeded ? 0 : 1)
    }
}
