import Testing
@testable import VistaCore

@Test func smokeTest() {
    #expect(VistaFormat.compactTokens(1_450_000) == "1.5M")
}
