import XCTest
@testable import Skala

/// Reads the real Mac it runs on, and checks the numbers against something known.
final class CollectorTests: XCTestCase {
    /// `yes` keeps one core busy, so it has to read as about 100% of a core. Apple chips count time in other units than Intel,
    /// and without converting them this would be 2%.
    func testABusyProcessReadsAsOneCore() throws {
        let busy = Process()
        busy.executableURL = URL(fileURLWithPath: "/usr/bin/yes")
        busy.standardOutput = FileHandle.nullDevice
        try busy.run()
        defer { busy.terminate() }

        let collector = ProcessCollector()
        _ = collector.sample()
        Thread.sleep(forTimeInterval: 2)
        let sample = collector.sample(limit: 1000)
        XCTAssertTrue(sample.hasCPUDeltas)
        let found = try XCTUnwrap(sample.topCPU.first { $0.pid == busy.processIdentifier })
        print("yes: \(found.cpuPercent)% of a core")
        XCTAssertGreaterThan(found.cpuPercent, 40)
        XCTAssertLessThan(found.cpuPercent, 115)
        XCTAssertGreaterThan(found.memoryBytes, 100_000)
    }

    func testCPU() {
        let collector = CPUCollector()
        _ = collector.collect()
        Thread.sleep(forTimeInterval: 1)
        let cpu = collector.collect()
        print("cpu: \(cpu)")
        XCTAssertEqual(cpu.coreUsages.count, ProcessInfo.processInfo.processorCount)
        XCTAssertGreaterThan(cpu.totalUsage, 0)
        XCTAssertLessThanOrEqual(cpu.totalUsage, 100)
        XCTAssertGreaterThanOrEqual(cpu.logicalCores, cpu.physicalCores)
        XCTAssertNotEqual(cpu.modelName, "Mac")
    }

    /// What is used and what is cached are different pages, so together they fit in the memory. With the wrong page size they
    /// would be four times too much or too little.
    func testMemory() {
        let memory = MemoryCollector().collect()
        print("memory: \(memory)")
        XCTAssertEqual(memory.totalBytes, ProcessInfo.processInfo.physicalMemory)
        let parts = memory.appBytes + memory.wiredBytes + memory.compressedBytes + memory.cachedBytes
        XCTAssertGreaterThan(Double(parts), Double(memory.totalBytes) * 0.25)
        XCTAssertLessThan(Double(parts), Double(memory.totalBytes) * 1.1)
    }

    func testDiskNetworkAndHeat() {
        let disk = DiskCollector().collect()
        print("disk: \(disk)")
        XCTAssertGreaterThan(disk.totalBytes, 10_000_000_000)
        XCTAssertLessThan(disk.usedBytes, disk.totalBytes)

        let network = NetworkCollector().collect()
        XCTAssertTrue(network.isConnected)

        let heat = ThermalCollector().collect()
        print("heat: \(heat)")
        if let degrees = heat.cpuTemperatureCelsius {
            XCTAssertTrue((15...115).contains(degrees))
        }
    }
}
