import Testing
@testable import GlassDockKit

struct FmtTests {
    @Test func rateSwitchesUnitAfterRounding() {
        #expect(Fmt.rate(999) == "999 B/s")
        #expect(Fmt.rate(999.6) == "1 KB/s")
        #expect(Fmt.rate(999_499) == "999 KB/s")
        #expect(Fmt.rate(999_500) == "1.0 MB/s")
        #expect(Fmt.rate(999_950_000) == "1.0 GB/s")
    }

    @Test func storageSwitchesToTerabytes() {
        #expect(Fmt.storage(999) == "999 GB")
        #expect(Fmt.storage(999.5) == "1.0 TB")
    }

    @Test func memoryIsBinary() {
        #expect(Fmt.memory(512 * 1_048_576) == "512 MB")
        #expect(Fmt.memory(1024 * 1_048_576) == "1.0 GB")
    }

    @Test func invalidValuesDoNotCrash() {
        #expect(Fmt.rate(.nan) == "0 B/s")
        #expect(Fmt.rate(-5) == "0 B/s")
        #expect(Fmt.storage(.infinity) == "0 GB")
        #expect(Fmt.memory(.nan) == "0 MB")
        #expect(Fmt.percent(.nan) == 0)
        #expect(Fmt.percent(2) == 100)
        #expect(Fmt.percent(-1) == 0)
        #expect(Fmt.percent(0.5) == 50)
    }
}
