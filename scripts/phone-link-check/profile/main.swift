import Foundation

// The test client supplies newly generated keys through an anonymous pipe.
// Keep the profile out of workflow logs, command arguments and artifacts.
guard let client = readLine(), let peer = readLine(),
      Data(base64Encoded: client)?.count == 32,
      Data(base64Encoded: peer)?.count == 32 else { exit(1) }
print(DevelopmentProvider.profile(clientKey: client, peerKey: peer), terminator: "")
