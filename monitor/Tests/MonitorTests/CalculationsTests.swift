import Testing
@testable import Monitor

@Test func percentages() {
    #expect(Calculations.percent(16.6, of: 24) == 69)
    #expect(Calculations.percent(1, of: 0) == nil)
    #expect(Calculations.diskUsedPercent(total: 1000, available: 337) == 66)
}

@Test func processorUse() {
    #expect(Calculations.cpuShares(ticks: [130, 60, 850, 60], previous: [100, 50, 800, 50]) == [40, 10, 50])
    #expect(Calculations.cpuShares(ticks: [9, 0, 10, 0], previous: [.max, 0, 0, 0]) == [50, 0, 50])
    #expect(Calculations.cpuShares(ticks: [1, 1, 1, 1], previous: [1, 1, 1, 1]) == nil)
}

@Test func networkCounters() {
    #expect(Calculations.counterIncrease(5, .max - 4) == 10)
    #expect(Calculations.counterIncrease(0, 1000) == 0)
}

@Test func text() {
    #expect(Calculations.percentText(69) == "69%")
    #expect(Calculations.percentText(nil) == "–")
    #expect(Calculations.rateText(97_000) == "97K")
    #expect(Calculations.rateText(999_499) == "999K")
    #expect(Calculations.rateText(999_500) == "1.0M")
    #expect(Calculations.rateText(5_900_000) == "5.9M")
    #expect(Calculations.rateText(12_400_000) == "12M")
    #expect(Calculations.rateText(nil) == "–")
}

@Test func processList() {
    let output = "PhysMem: 16G used\n\nPID    MEM    COMMAND\n501    2945M+ Safari Web Conte\n88*    2G     ArqAgent\n7      512K   mdworker\n"
    #expect(Processes.parseMemory(output) == [
        ProcessUsage(name: "Safari Web Conte", amount: 2945 << 20, pid: 501),
        ProcessUsage(name: "ArqAgent", amount: 2 << 30, pid: 88),
        ProcessUsage(name: "mdworker", amount: 512 << 10, pid: 7),
    ])
    #expect(Calculations.memoryText(409 << 20) == "409 MB")
    #expect(Calculations.memoryText(2 << 30) == "2.0 GB")
}

@Test func processGroups() {
    let processes = [
        ProcessUsage(name: "Web", amount: 100, pid: 1),
        ProcessUsage(name: "Agent", amount: 150, pid: 2),
        ProcessUsage(name: "Web", amount: 100, pid: 3),
        ProcessUsage(name: "Small", amount: 10, pid: 4),
    ]
    #expect(Processes.grouped(processes, count: 2) == [
        ProcessUsage(name: "Web (2)", amount: 200),
        ProcessUsage(name: "Agent", amount: 150),
    ])
}

@Test func statusImage() {
    let idle = StatusImage.make(up: "0K", down: "0K", ssd: "1%", cpu: "1%", memory: "1%")
    let busy = StatusImage.make(up: "888.8M", down: "888.8M", ssd: "100%", cpu: "100%", memory: "100%")
    #expect(idle.size == busy.size)
    #expect(idle.size.height == 22)
    #expect(idle.isTemplate)
}

@Test func processorShares() {
    #expect(Calculations.cpuShares(ticks: [8, 4, 86, 2], previous: [0, 0, 0, 0]) == [10, 4, 86])
    let output = "PID    %CPU COMMAND\n5      0.0  idle\n\nPID    %CPU COMMAND\n7      14.2 Safari\n"
    #expect(Processes.parseCPU(output) == [ProcessUsage(name: "Safari", amount: 142, pid: 7)])
}

@Test func networkTraffic() {
    let output = ",bytes_in,bytes_out,\nold.9,5,5,\n,bytes_in,bytes_out,\ncom.apple.Web.26,10,20,\nArqAgent.27,1,100,\nidle.3,0,0,\n"
    #expect(Processes.grouped(Traffic.parse(output), count: 5) == [
        ProcessTraffic(name: "ArqAgent", down: 1, up: 100),
        ProcessTraffic(name: "com.apple.Web", down: 10, up: 20),
        ProcessTraffic(name: "idle", down: 0, up: 0),
    ])
    #expect(Calculations.rateText(491) == "0K")
    #expect(Calculations.rateText(555) == "1K")
    #expect(Calculations.rateText(5_000_000) == "5.0M")
}

@Test func storage() {
    #expect(Calculations.storageText(994_662_584_320) == "995 GB")
    #expect(Calculations.storageText(nil) == "–")
}

@Test func usageHistory() {
    #expect(Calculations.history([], adding: 5, limit: 2) == [5])
    #expect(Calculations.history([1, 2], adding: 3, limit: 2) == [2, 3])
}

@Test func networkScale() {
    #expect(Calculations.graphPeak([], []) == 10_000)
    #expect(Calculations.graphPeak([50_000], [20_000, 90_000]) == 90_000)
}

@Test func fullNames() {
    #expect(Processes.fullName("AVeryLongProcess", path: "/usr/libexec/AVeryLongProcessName") == "AVeryLongProcessName")
    #expect(Processes.fullName("Safari Web Conte", path: "/x/com.apple.WebKit.WebContent") == "Safari Web Conte")
    #expect(Processes.fullName("kernel_task", path: nil) == "kernel_task")
}

@Test func shortNames() {
    #expect(Processes.short("com.apple.ExampleBroker") == "ExampleBroker")
    #expect(Processes.short("com.example.Helper") == "com.example.Helper")
}
