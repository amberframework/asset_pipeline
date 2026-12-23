import UIKit
import XCTest
@main class AppDelegate: UIResponder, UIApplicationDelegate, XCTestObservation {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds); window!.rootViewController = UIViewController(); window!.makeKeyAndVisible()
        XCTestObservationCenter.shared.addTestObserver(self)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let s = XCTestSuite(name: "Cascade"); s.addTest(XCTestSuite(forTestCaseClass: CascadeCardTests.self)); s.addTest(XCTestSuite(forTestCaseClass: CascadePromptTests.self)); s.run()
            print("RUN \(s.testRun!.executionCount) tests, \(s.testRun!.totalFailureCount) failures"); fflush(stdout); exit(0)
        }
        return true
    }
    func testCaseWillStart(_ t: XCTestCase) { print("START \(t.name)") }
    func testCase(_ t: XCTestCase, didRecord i: XCTIssue) { print("FAIL \(t.name) line \(i.sourceCodeContext.location?.lineNumber ?? 0): \(i.compactDescription)") }
}
