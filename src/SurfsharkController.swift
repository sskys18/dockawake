import Foundation

/// Picks the Surfshark country of the OCI exit node (node IP from `LocalConfig`). Devices that use
/// the exit node (iPhone, iPad, through the Tailscale app) leave through that country. This Mac
/// never selects the exit node itself: the hotspot-proxy watcher clears it on every network
/// change, because the Mac either goes direct (normal networks) or through the phone proxy (our
/// hotspot), and an exit node selected without its routes would only send DNS abroad.
/// The country is switched on OCI through a forced-command SSH key that can only run `surfshark-switch`.
enum SurfsharkState: Equatable {
    case server(String)
    case unavailable(String)
}

struct SurfsharkServer: Equatable {
    let id: String
    let label: String

    static let all = [
        SurfsharkServer(id: "kr-seo", label: "Korea · Seoul"),
        SurfsharkServer(id: "jp-tok", label: "Japan · Tokyo"),
        SurfsharkServer(id: "sg-sng", label: "Singapore"),
        SurfsharkServer(id: "us-lax", label: "US · Los Angeles"),
        SurfsharkServer(id: "uk-lon", label: "UK · London"),
        SurfsharkServer(id: "hk-hkg", label: "Hong Kong"),
    ]

    static func label(for id: String) -> String {
        all.first { $0.id == id }?.label ?? id
    }
}

final class SurfsharkController {
    static let sshPath = "/usr/bin/ssh"
    static let switchKey = NSHomeDirectory() + "/.ssh/dockawake_surfshark"

    private let runner: CommandRunning
    private let nodeIP: String?
    private let queue = DispatchQueue(label: "com.dockawake.surfshark", qos: .userInitiated)

    init(nodeIP: String?, runner: CommandRunning = CommandRunner()) {
        self.nodeIP = nodeIP
        self.runner = runner
    }

    func currentState() -> SurfsharkState {
        guard nodeIP != nil else { return .unavailable("not configured") }
        return remote("status").map(SurfsharkState.server) ?? .unavailable("OCI unreachable")
    }

    /// Switches OCI to `server` off the main thread and reports what OCI answered.
    func select(server: String, completion: @escaping (SurfsharkState) -> Void) {
        queue.async {
            let state: SurfsharkState
            if self.nodeIP == nil {
                state = .unavailable("not configured")
            } else if self.remote(server) == server {
                state = .server(server)
            } else {
                state = .unavailable("switch to \(server) failed")
            }
            DispatchQueue.main.async { completion(state) }
        }
    }

    private func remote(_ command: String) -> String? {
        guard let nodeIP else { return nil }
        let result = runner.run(
            executable: Self.sshPath,
            arguments: ["-i", Self.switchKey, "-o", "IdentitiesOnly=yes", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8",
                        "ubuntu@\(nodeIP)", command],
            outputLimit: 4096,
            timeout: 30)
        guard result.succeeded else { return nil }
        let text = String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
