import XCTest
@testable import Skala

/// Reads the real Mac it runs on, and checks the numbers against something known.
final class CollectorTests: XCTestCase {
    private func run(_ path: String, _ arguments: String...) throws -> String {
        let tool = Process(), output = Pipe()
        tool.executableURL = URL(fileURLWithPath: path)
        tool.arguments = arguments
        tool.standardOutput = output
        tool.standardError = FileHandle.nullDevice
        try tool.run()
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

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

    /// Against `vm_stat`, which counts for itself. Apple chips have pages of 16 KB, and Intel of 4 KB.
    func testMemory() throws {
        let text = try run("/usr/bin/vm_stat")
        let memory = MemoryCollector().collect()
        print("memory: \(memory)")

        func number(after label: String) throws -> Double {
            let rest = text[try XCTUnwrap(text.range(of: label)).upperBound...].drop { !$0.isNumber }
            return try XCTUnwrap(Double(rest.prefix { $0.isNumber }))
        }
        let wired = try number(after: "Pages wired down:") * number(after: "page size of")
        XCTAssertEqual(Double(memory.wiredBytes), wired, accuracy: wired * 0.25)

        XCTAssertEqual(memory.totalBytes, ProcessInfo.processInfo.physicalMemory)
        let parts = memory.appBytes + memory.wiredBytes + memory.compressedBytes + memory.cachedBytes
        XCTAssertLessThan(Double(parts), Double(memory.totalBytes) * 1.1)
    }

    func testDiskNetworkAndHeat() throws {
        let disk = DiskCollector().collect()
        print("disk: \(disk)")
        XCTAssertGreaterThan(disk.totalBytes, 10_000_000_000)
        XCTAssertLessThan(disk.usedBytes, disk.totalBytes)

        let network = NetworkCollector().collect()
        // The way out according to macOS. There is none when offline, and through a VPN it isn't one of the Mac's own.
        let way = try run("/sbin/route", "-n", "get", "default").firstMatch(of: #/interface: (en\d+)/#)
        print("network: \(network.interfaceName), macOS says \(way.map { String($0.1) } ?? "none")")
        if let way {
            XCTAssertTrue(network.isConnected)
            XCTAssertEqual(network.interfaceName, String(way.1))
        }

        let heat = ThermalCollector().collect()
        print("heat: \(heat)")
        if let degrees = heat.cpuTemperatureCelsius {
            XCTAssertTrue((15...115).contains(degrees))
        }
    }
}
