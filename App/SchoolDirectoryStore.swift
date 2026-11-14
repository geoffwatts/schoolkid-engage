import Foundation
import LMSKit

/// The shared school list, kept only on GitHub (`schools.json` in the public repo) so schools added there show up
/// without an app update. It starts from the last copy downloaded, then fetches the latest. Until a first download
/// succeeds the list is empty and the address can still be typed. The download is a plain GET of a public file;
/// nothing about the user or their school is sent.
@MainActor
final class SchoolDirectoryStore: ObservableObject {
    static let shared = SchoolDirectoryStore()
    static let remoteURL = URL(string: "https://raw.githubusercontent.com/geoffwatts/schoolkid-engage/main/schools.json")!

    @Published private(set) var directory: SchoolDirectory
    private var refreshed = false
    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("schools.json")
    }

    private init() {
        directory = (try? Data(contentsOf: Self.cacheURL)).flatMap { try? SchoolDirectory(json: $0) } ?? SchoolDirectory(schools: [])
    }

    /// Fetches the latest list once per launch; on failure the current list stays.
    func refresh() async {
        guard !refreshed else { return }
        refreshed = true
        #if DEBUG
        // `-SchoolListFile /path/to/schools.json` tries an unpublished list in the simulator.
        if let path = UserDefaults.standard.string(forKey: "SchoolListFile") {
            if let data = FileManager.default.contents(atPath: path), let list = try? SchoolDirectory(json: data) { directory = list }
            return
        }
        #endif
        var request = URLRequest(url: Self.remoteURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let latest = try? SchoolDirectory(json: data), !latest.schools.isEmpty else { refreshed = false; return }
        try? data.write(to: Self.cacheURL, options: .atomic)
        if latest != directory { directory = latest }
    }
}
