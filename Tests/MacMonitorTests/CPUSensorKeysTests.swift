import Testing
@testable import MacMonitor

@Test func eachChipGetsItsOwnSensorKeys() {
    #expect(CPUSensorKeys.forChip("Apple M1").contains("Tp0T"))
    #expect(CPUSensorKeys.forChip("Apple M1 Max").contains("Tp0T"))
    #expect(CPUSensorKeys.forChip("Apple M2 Pro").contains("Tp1h"))
    #expect(CPUSensorKeys.forChip("Apple M3").contains("Tp01"))
    #expect(!CPUSensorKeys.forChip("Apple M3").contains("Tf04"))
    #expect(CPUSensorKeys.forChip("Apple M3 Pro").contains("Tf04"))
    #expect(!CPUSensorKeys.forChip("Apple M3 Max").contains("Tp01"))
    #expect(CPUSensorKeys.forChip("Apple M4 Pro").contains("Tp0V"))
    #expect(CPUSensorKeys.forChip("Apple M5").contains("Tp00"))
}

@Test func unknownChipsFallBackToDieSensors() {
    #expect(CPUSensorKeys.forChip("").isEmpty)
    #expect(CPUSensorKeys.forChip("Intel(R) Core(TM) i7").isEmpty)
    #expect(CPUSensorKeys.forChip("Apple M9").isEmpty)
}
