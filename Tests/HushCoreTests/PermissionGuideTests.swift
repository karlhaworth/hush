import Testing
@testable import HushCore

@Suite struct PermissionGuideTests {
    @Test(arguments: CallApp.allCases)
    func asksOnlyForTheOneApp(app: CallApp) {
        let text = PermissionGuide.steps(for: app).joined(separator: "\n")
        #expect(text.contains("Choose \(app.displayName)"))
        #expect(text.contains("Choose Apps"))
        #expect(text.contains("At Any Time"))
        for other in CallApp.allCases where other != app { #expect(!text.contains(other.displayName)) }
    }
}
