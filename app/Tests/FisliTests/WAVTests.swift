import XCTest

@testable import Fisli

final class WAVTests: FisliTestCase {
  /// 16 bit'e çevirmenin en büyük hatası
  private let step = 1 / Float(Int16.max) + 1e-6

  func testRoundTrip() throws {
    let samples: [Float] = [0, 0.5, -0.5, 0.25, -0.25, 1, -1, 0.001, -0.999]
    let url = try makeTemporaryDirectory().appendingPathComponent("kayit.wav")
    try WAV.encode(samples).write(to: url)
    let read = try WAV.readSamples(from: url)
    XCTAssertEqual(read.count, samples.count)
    for (original, decoded) in zip(samples, read) {
      XCTAssertEqual(original, decoded, accuracy: step)
    }
  }

  func testLongRoundTrip() throws {
    // Bir saniyelik 440 Hz
    let samples = (0..<16_000).map { Float(sin(Double($0) * 2 * .pi * 440 / 16_000)) * 0.8 }
    let url = try makeTemporaryDirectory().appendingPathComponent("ton.wav")
    try WAV.encode(samples).write(to: url)
    let read = try WAV.readSamples(from: url)
    XCTAssertEqual(read.count, samples.count)
    XCTAssertLessThanOrEqual(zip(samples, read).map { abs($0 - $1) }.max() ?? 1, step)
  }

  func testHeader() {
    let data = WAV.encode([0, 0, 0])
    XCTAssertEqual(data.count, 44 + 6)
    XCTAssertEqual(String(decoding: data[0..<4], as: UTF8.self), "RIFF")
    XCTAssertEqual(uint32(data, at: 4), UInt32(36 + 6))
    XCTAssertEqual(String(decoding: data[8..<16], as: UTF8.self), "WAVEfmt ")
    XCTAssertEqual(uint32(data, at: 16), 16)
    XCTAssertEqual(uint16(data, at: 20), 1, "PCM")
    XCTAssertEqual(uint16(data, at: 22), 1, "mono")
    XCTAssertEqual(uint32(data, at: 24), 16_000)
    XCTAssertEqual(uint32(data, at: 28), 32_000, "bayt/sn")
    XCTAssertEqual(uint16(data, at: 32), 2)
    XCTAssertEqual(uint16(data, at: 34), 16)
    XCTAssertEqual(String(decoding: data[36..<40], as: UTF8.self), "data")
    XCTAssertEqual(uint32(data, at: 40), 6)
  }

  func testClampsOutOfRangeSamples() throws {
    let url = try makeTemporaryDirectory().appendingPathComponent("tasan.wav")
    // NaN da çökertmemeli
    try WAV.encode([2, -3, .infinity, -.infinity, .nan]).write(to: url)
    XCTAssertEqual(try WAV.readSamples(from: url), [1, -1, 1, -1, 1])
  }

  func testEmpty() throws {
    let url = try makeTemporaryDirectory().appendingPathComponent("bos.wav")
    try WAV.encode([]).write(to: url)
    XCTAssertEqual(try WAV.readSamples(from: url), [])
  }

  func testSkipsUnknownChunksWithPadding() throws {
    // fmt ile data arasına tek uzunlukta (dolgu baytlı) bir LIST parçası
    var data = WAV.encode([0.5, -0.5])
    var extra = Data("LIST".utf8)
    withUnsafeBytes(of: UInt32(3).littleEndian) { extra.append(contentsOf: $0) }
    extra.append(contentsOf: [1, 2, 3, 0])
    data.insert(contentsOf: extra, at: 36)
    let url = try makeTemporaryDirectory().appendingPathComponent("liste.wav")
    try data.write(to: url)
    let read = try WAV.readSamples(from: url)
    XCTAssertEqual(read.count, 2)
    XCTAssertEqual(read[0], 0.5, accuracy: step)
    XCTAssertEqual(read[1], -0.5, accuracy: step)
  }

  func testMissingDataChunkThrows() throws {
    let header = WAV.encode([]).prefix(36)
    let url = try makeTemporaryDirectory().appendingPathComponent("bozuk.wav")
    try header.write(to: url)
    XCTAssertThrowsError(try WAV.readSamples(from: url))
  }

  private func uint32(_ data: Data, at offset: Int) -> UInt32 {
    data[offset..<offset + 4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
  }

  private func uint16(_ data: Data, at offset: Int) -> UInt16 {
    data[offset..<offset + 2].withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) }
  }
}
