import Foundation
import XCTest

@testable import Fisli

/// Ortak taban: günlük satırları gerçek ~/Library/Logs/Fisli.log'a değil ekrana gider
class FisliTestCase: XCTestCase {
  override class func setUp() {
    super.setUp()
    Log.printInstead = true
  }

  /// Her test için boş bir geçici klasör; test bitince silinir
  func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("FisliTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    return url
  }
}
