import XCTest

@testable import Fisli

final class RecorderTests: FisliTestCase {
  func testLatencySummary() {
    let latency = Recorder.Latency(
      startCall: 41.6, firstSample: 38.2, firstBuffer: 142.9, leadingSilence: 0, wasPrepared: true)
    XCTAssertEqual(
      latency.summary,
      "Mikrofon: ilk ses +38 ms (açılış 42 ms, ilk tampon +143 ms, baştaki sessizlik 0 ms, hazır motor)"
    )
  }

  func testLatencySummaryWithoutAudio() {
    let latency = Recorder.Latency(
      startCall: 120, firstSample: nil, firstBuffer: nil, leadingSilence: 0, wasPrepared: false)
    XCTAssertEqual(latency.summary, "Mikrofon: hiç ses gelmedi (açılış 120 ms, soğuk motor)")
  }

  func testThisProcessIsNotRecording() {
    // Salt okunur CoreAudio sorgusu: mikrofonu açmaz, izin sormaz
    XCTAssertFalse(AudioInput.isThisProcessRecording)
    XCTAssertFalse(AudioInput.isRecording(pid: -1))
  }
}
