import Foundation
import Testing

struct VerifiedDocumentTests {
    private let fixture = SyntheticDocumentSample.large.data

    @Test func offersShortAndLargeSyntheticSamples() {
        let short = SyntheticDocumentSample.short
        #expect(short.label == "Short (43 bytes)")
        #expect(short.filename == "sotto-test-document.bin")
        #expect(short.data == Data("Sotto Authenticator synthetic save fixture\n".utf8))
        #expect(short.data.count == 43)

        let large = SyntheticDocumentSample.large
        #expect(large.label == "Large (16,385 bytes)")
        #expect(large.filename == "sotto-test-document-large.bin")
        #expect(large.data.count == 16_385)
        #expect(large.data == Data((0..<16_385).map { UInt8(truncatingIfNeeded: $0) }))
    }

    @Test func verifiesOfferedSamplesAndEmptyFiles() throws {
        for bytes in SyntheticDocumentSample.allCases.map(\.data) + [Data()] {
            try withSavedFile(bytes) { url in
                try VerifiedDocument.check(at: url, against: bytes)
            }
        }
    }

    @Test(arguments: [8_192, 16_384])
    func verifiesFilesThatEndExactlyOnAReadBoundary(length: Int) throws {
        let expected = Data(fixture.prefix(length))

        try withSavedFile(expected) { url in
            try VerifiedDocument.check(at: url, against: expected)
        }
        try withSavedFile(expected + Data([0])) { url in
            #expect(throws: CocoaError(.fileReadCorruptFile)) {
                try VerifiedDocument.check(at: url, against: expected)
            }
        }
    }

    @Test func rejectsTruncationTrailingBytesAndSameLengthCorruption() throws {
        var changed = fixture
        changed[8192] ^= 1
        for saved in [fixture.dropLast(), fixture + Data([0]), changed] {
            try withSavedFile(saved) { url in
                #expect(throws: CocoaError(.fileReadCorruptFile)) {
                    try VerifiedDocument.check(at: url, against: fixture)
                }
            }
        }
    }

    @Test func propagatesCloseFailureAfterMatchingBytes() throws {
        try withSavedFile(fixture) { url in
            #expect(throws: CloseFailure.simulated) {
                try VerifiedDocument.check(at: url, against: fixture) { handle in
                    try handle.close()
                    throw CloseFailure.simulated
                }
            }
        }
    }

    @Test func preservesMismatchWhenCleanupAlsoFails() throws {
        try withSavedFile(fixture.dropLast()) { url in
            var closes = 0
            #expect(throws: CocoaError(.fileReadCorruptFile)) {
                try VerifiedDocument.check(at: url, against: fixture) { handle in
                    closes += 1
                    try handle.close()
                    throw CloseFailure.simulated
                }
            }
            #expect(closes == 1)
        }
    }

    private enum CloseFailure: Error { case simulated }

    @Test func requiresAReadableDestination() throws {
        try withSavedFile(fixture) { url in
            try FileManager.default.removeItem(at: url)
            #expect(throws: (any Error).self) {
                try VerifiedDocument.check(at: url, against: fixture)
            }
        }
    }

    private func withSavedFile(_ bytes: Data, check: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "fixture.bin")
        try bytes.write(to: url)
        try check(url)
    }
}
