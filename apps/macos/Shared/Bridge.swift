import Foundation

enum Bridge {
  static let hostName = "local.ytiv.mac"
  static let extensionOrigin = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/"
  // A development build must never answer for the installed release (or vice versa).
  #if DEBUG
    static let name = (hostName + ".debug.handshake") as CFString
  #else
    static let name = (hostName + ".release.handshake") as CFString
  #endif
  static let request: Int32 = 1
}
