import SwiftUI

struct StreamStatisticsView: View {
    let channel: Channel
    let engine: any PlaybackEngine
    @State private var sample: OutpaceAPI.StreamStatistics?
    @State private var memoryBytes: Int64?

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Bitrate")
                Text(sample?.bitrate.map { String(format: "%.1f Mb/s", $0 / 1e6) } ?? "—")
                Text("Peers")
                Text(sample?.peers.map(String.init) ?? "—")
            }
            GridRow {
                Text("Buffer")
                Text(sample?.bufferMilliseconds.map { String(format: "%.1f s", $0 / 1000) } ?? "—")
                Text("Outpace")
                Text(memoryBytes.map { "\($0 / 1_048_576) MiB" } ?? "—")
            }
        }.font(.caption).monospacedDigit().task {
            while !Task.isCancelled {
                let next = await OutpaceAPI.statistics(for: channel)
                guard !Task.isCancelled else { return }
                sample = next
                memoryBytes = engine.memoryBytes
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }
}
