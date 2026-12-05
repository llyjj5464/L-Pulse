// Copyright (C) 2026 Thunder
// SPDX-License-Identifier: GPL-3.0-or-later

import Testing
import Darwin
@testable import TrafficWindow
@testable import CPU
@testable import Fan
@testable import Memory

@Suite struct NettopParserTests {
    /// nettop -n -P -x -L 1 -J bytes_in,bytes_out 的真实输出形态：
    /// 首列是“名称.pid”，末尾有一个空字段，表头首列为空。
    @Test func parsesTypicalOutput() {
        let text = """
        ,bytes_in,bytes_out,
        Google Chrome Helper.8123,1048576,20480,
        nsurlsessiond.312,4096,8192,
        """
        let samples = NettopParser.parse(text)
        #expect(samples.count == 2)
        #expect(samples[0].pid == 8123)
        #expect(samples[0].name == "Google Chrome Helper")
        #expect(samples[0].bytesIn == 1048576)
        #expect(samples[0].bytesOut == 20480)
        #expect(samples[1].pid == 312)
    }

    @Test func skipsHeaderAndMalformedLines() {
        let text = """
        ,bytes_in,bytes_out,
        notapid,1,2,
        .999,1,2,
        Noname.,1,2,
        short.1,1
        """
        #expect(NettopParser.parse(text).isEmpty)
    }

    /// 进程名里可能带点（如 com.apple.WebKit.Networking），pid 取最后一段。
    @Test func splitsNameAndPidAtLastDot() {
        let samples = NettopParser.parse(",bytes_in,bytes_out,\ncom.apple.WebKit.Networking.456,100,200,")
        #expect(samples.count == 1)
        #expect(samples[0].name == "com.apple.WebKit.Networking")
        #expect(samples[0].pid == 456)
    }

    /// 列序跟表头走，不按位置数：nettop 帮助写明 -J 的列序可能在后续版本变化。
    @Test func readsColumnsByHeaderNameNotPosition() {
        let samples = NettopParser.parse("""
        ,bytes_out,bytes_in,
        Chrome.1,200,100,
        """)
        #expect(samples.count == 1)
        #expect(samples[0].bytesIn == 100)
        #expect(samples[0].bytesOut == 200)

        // 列更多时同样按名字取
        let wide = NettopParser.parse("""
        ,bytes_in,iface,bytes_out,
        Safari.2,300,en0,400,
        """)
        #expect(wide.count == 1)
        #expect(wide[0].bytesIn == 300)
        #expect(wide[0].bytesOut == 400)
    }

    /// 表头缺列或没有表头时不猜位置，返回空（采样层会据此报错，而不是静默算错速率）。
    @Test func missingHeaderYieldsNothing() {
        #expect(NettopParser.parse("Chrome.1,100,200,").isEmpty)
        #expect(NettopParser.parse("").isEmpty)
        #expect(NettopParser.columnIndices(in: ",time,bytes\n,1,2\n") == nil)
    }
}

@Suite struct TrafficRateCalculatorTests {
    private func sample(pid: Int = 1, bytesIn: UInt64, bytesOut: UInt64) -> ProcessSample {
        ProcessSample(pid: pid, name: "app", bytesIn: bytesIn, bytesOut: bytesOut)
    }

    /// 速率 = 差值 ÷ 实际间隔。
    @Test func rateIsDeltaOverActualInterval() {
        let rate = TrafficRateCalculator.rate(
            current: sample(bytesIn: 3000, bytesOut: 1000),
            previous: sample(bytesIn: 1000, bytesOut: 250),
            interval: 2
        )
        #expect(rate == TrafficRateCalculator.Rate(download: 1000, upload: 375))
    }

    /// 首帧没有前一帧（interval 为 0），不产生速率。
    @Test func firstSampleHasNoRate() {
        #expect(TrafficRateCalculator.rate(
            current: sample(bytesIn: 500, bytesOut: 500),
            previous: sample(bytesIn: 0, bytesOut: 0),
            interval: 0
        ) == nil)
    }

    /// 进程重启后累计值归零：差值按 0 处理，不能算出巨大值；收发都为 0 时不算活跃。
    @Test func counterResetYieldsZeroInsteadOfUnderflow() {
        let rate = TrafficRateCalculator.rate(
            current: sample(bytesIn: 10, bytesOut: 20),
            previous: sample(bytesIn: 1_000_000, bytesOut: 2_000_000),
            interval: 1
        )
        #expect(rate == nil)
    }

    /// 只有上行有增量时也要出速率。
    @Test func uploadOnlyActivityCounts() {
        let rate = TrafficRateCalculator.rate(
            current: sample(bytesIn: 100, bytesOut: 600),
            previous: sample(bytesIn: 100, bytesOut: 100),
            interval: 1
        )
        #expect(rate?.download == 0)
        #expect(rate?.upload == 500)
    }
}

@Suite struct InterfaceTrafficSamplerTests {
    /// 回环标志曾经判断反了：只统计 lo0，而回环收发字节相等，菜单栏上下行看起来一模一样。
    @Test func loopbackFlagIsDetected() {
        #expect(InterfaceTrafficSampler.isLoopback(flags: IFF_LOOPBACK))
        #expect(!InterfaceTrafficSampler.isLoopback(flags: IFF_UP | IFF_RUNNING))
        #expect(!InterfaceTrafficSampler.isLoopback(flags: 0))
    }
}

@Suite struct MemoryCalculatorTests {
    /// 应用内存 = (internal - purgeable) × 页大小；已用 = app + wired + compressed。
    @Test func snapshotSplitsMemoryIntoBuckets() {
        let snapshot = MemoryCalculator.snapshot(
            totalBytes: 4_000, pageSize: 2, internalPages: 1_000, purgeablePages: 100,
            wiredPages: 200, compressorPages: 50
        )
        #expect(snapshot.app == 1_800)
        #expect(snapshot.wired == 400)
        #expect(snapshot.compressed == 100)
        #expect(snapshot.used == 2_300)
        #expect(snapshot.available == 1_700)
        #expect(abs(snapshot.usage - 0.575) < 1e-9)
    }

    /// 三项之和超过物理总量时（统计口径不同步时会出现），已用封顶在总量，可用不为负。
    @Test func usedMemoryIsCappedAtPhysicalTotal() {
        let snapshot = MemoryCalculator.snapshot(
            totalBytes: 2_000, pageSize: 2, internalPages: 1_000, purgeablePages: 100,
            wiredPages: 200, compressorPages: 50
        )
        #expect(snapshot.used == 2_000)
        #expect(snapshot.available == 0)
        #expect(snapshot.usage == 1)
    }

    @Test func purgeableNeverExceedsInternal() {
        let snapshot = MemoryCalculator.snapshot(
            totalBytes: 1_000, pageSize: 1, internalPages: 10, purgeablePages: 50,
            wiredPages: 0, compressorPages: 0
        )
        #expect(snapshot.app == 0)
        #expect(snapshot.used == 0)
    }
}

@Suite struct CPUUsageCalculatorTests {
    private func ticks(_ user: UInt64, _ system: UInt64, _ idle: UInt64, _ nice: UInt64 = 0) -> CoreCPUTicks {
        CoreCPUTicks(user: user, system: system, idle: idle, nice: nice)
    }

    @Test func computesBusyRatioFromDeltas() {
        let usages = CPUUsageCalculator.usages(
            current: [ticks(60, 20, 120)],
            previous: [ticks(50, 10, 100)]
        )
        // 忙碌增量 20，总增量 40 → 50%
        #expect(usages.count == 1)
        #expect(abs(usages[0] - 0.5) < 1e-9)
    }

    @Test func counterResetYieldsZeroInsteadOfUnderflow() {
        // 计数器归零（进程重启 / 采样回绕）时差值按 0 处理，不能算出巨大值
        let usages = CPUUsageCalculator.usages(
            current: [ticks(10, 5, 20)],
            previous: [ticks(1000, 500, 2000)]
        )
        #expect(usages == [0])
    }

    @Test func totalUsageWeightsByCoreBusyTime() {
        let current = [ticks(90, 0, 10), ticks(10, 0, 90)]
        let previous = [ticks(0, 0, 0), ticks(0, 0, 0)]
        // 两核各 100 tick，忙碌 100 → 整机 50%
        #expect(abs(CPUUsageCalculator.totalUsage(current: current, previous: previous) - 0.5) < 1e-9)
    }

    @Test func mismatchedCoreCountsGiveEmptyResult() {
        #expect(CPUUsageCalculator.usages(current: [ticks(1, 1, 1)], previous: []).isEmpty)
        #expect(CPUUsageCalculator.totalUsage(current: [], previous: []) == 0)
    }
}

@Suite struct SMCValueTests {
    @Test func decodesLittleEndianFloat() {
        // Apple Silicon 风扇转速：flt 小端 float，1800.0
        let bytes: [UInt8] = [0x00, 0x00, 0xE1, 0x44]
        #expect(SMCValue.decode(bytes: bytes, type: SMCValue.floatType) == 1800.0)
    }

    @Test func decodesFPE2FixedPoint() {
        // Intel：fpe2 是 14.2 定点大端，raw 0x1C20 = 7200 → 1800.0
        let bytes: [UInt8] = [0x1C, 0x20]
        #expect(SMCValue.decode(bytes: bytes, type: SMCValue.fpe2Type) == 1800.0)
    }

    @Test func decodesUInt8FanCount() {
        #expect(SMCValue.decode(bytes: [2], type: SMCValue.uint8Type) == 2)
    }

    @Test func rejectsTruncatedOrUnknownData() {
        #expect(SMCValue.decode(bytes: [0x00, 0x00], type: SMCValue.floatType) == nil)
        #expect(SMCValue.decode(bytes: [0x01], type: SMC.fourCharCode("sp78")) == nil)
    }
}
