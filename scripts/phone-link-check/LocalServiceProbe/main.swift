import Foundation

// One base64-encoded packet per line over the check's anonymous pipes.
// A drop has an explicit response so EOF or a crash can never pass a check.
while let line = readLine() {
    guard let packet = Data(base64Encoded: line), !packet.isEmpty else { exit(1) }
    let result = LocalPhonePackets.reply(to: packet)?.base64EncodedString() ?? "DROP"
    try FileHandle.standardOutput.write(contentsOf: Data((result + "\n").utf8))
}
