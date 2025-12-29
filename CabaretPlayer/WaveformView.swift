import SwiftUI
import AVFoundation
import Accelerate
import os.log

private let waveformLogger = Logger(subsystem: "com.cabaret.CabaretPlayer", category: "WaveformView")

struct WaveformView: View {
    let song: Song?
    let currentTime: TimeInterval
    let duration: TimeInterval
    let onSeek: (TimeInterval) -> Void
    let onWaveformExtracted: (([Float]) -> Void)?

    @State private var waveformSamples: [Float] = []
    @State private var isLoading = false

    private let sampleCount = 150  // Number of bars to display

    init(song: Song?, currentTime: TimeInterval, duration: TimeInterval, onSeek: @escaping (TimeInterval) -> Void, onWaveformExtracted: (([Float]) -> Void)? = nil) {
        self.song = song
        self.currentTime = currentTime
        self.duration = duration
        self.onSeek = onSeek
        self.onWaveformExtracted = onWaveformExtracted
    }

    var body: some View {
        GeometryReader { geometry in
            let barWidth = max(2, (geometry.size.width - CGFloat(sampleCount - 1)) / CGFloat(sampleCount))
            let spacing: CGFloat = 1

            ZStack(alignment: .leading) {
                // Background waveform (unplayed portion)
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(Array(waveformSamples.enumerated()), id: \.offset) { index, sample in
                        WaveformBar(amplitude: sample, color: .secondary.opacity(0.5), width: barWidth)
                    }
                }

                // Played portion overlay
                if duration > 0 && !waveformSamples.isEmpty {
                    let progress = min(currentTime / duration, 1.0)
                    HStack(alignment: .center, spacing: spacing) {
                        ForEach(Array(waveformSamples.enumerated()), id: \.offset) { index, sample in
                            WaveformBar(amplitude: sample, color: .accentColor, width: barWidth)
                        }
                    }
                    .mask(
                        Rectangle()
                            .frame(width: geometry.size.width * progress)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    )
                }

                // Empty state placeholder
                if waveformSamples.isEmpty && !isLoading {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(0.2))
                        .frame(height: 50)
                }

                // Loading indicator
                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                            .scaleEffect(0.7)
                        Spacer()
                    }
                }
            }
            .frame(height: 50)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        guard duration > 0 else { return }
                        let progress = max(0, min(value.location.x / geometry.size.width, 1.0))
                        onSeek(duration * progress)
                    }
            )
        }
        .frame(height: 50)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
        )
        .onChange(of: song?.id) { _, _ in
            loadWaveform()
        }
        .onAppear {
            loadWaveform()
        }
    }

    private func loadWaveform() {
        let loadStart = CFAbsoluteTimeGetCurrent()
        waveformLogger.info("⏱️ loadWaveform() START for: \(song?.title ?? "nil")")

        guard let song = song, !song.isPauseTrack else {
            waveformSamples = []
            waveformLogger.info("⏱️ loadWaveform() END (no song/pause): \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms")
            return
        }

        // Use cached waveform if available
        if let cached = song.waveformSamples, !cached.isEmpty {
            waveformSamples = cached
            waveformLogger.info("⏱️ loadWaveform() END (CACHED): \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms - \(cached.count) samples")
            return
        }

        waveformLogger.info("⏱️ No cache found, extracting waveform...")
        guard let url = song.accessSecurityScopedURL() else {
            waveformSamples = Array(repeating: 0.3, count: sampleCount)
            waveformLogger.info("⏱️ loadWaveform() END (no URL): \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms")
            return
        }

        isLoading = true

        Task.detached {
            let extractStart = CFAbsoluteTimeGetCurrent()
            let samples = await extractWaveformSamples(from: url, count: sampleCount)
            url.stopAccessingSecurityScopedResource()
            waveformLogger.info("⏱️ extractWaveformSamples took: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - extractStart) * 1000))ms")

            await MainActor.run {
                waveformSamples = samples
                isLoading = false
                // Save to song for caching
                onWaveformExtracted?(samples)
                waveformLogger.info("⏱️ loadWaveform() END (extracted): \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms")
            }
        }
    }

    private func extractWaveformSamples(from url: URL, count: Int) async -> [Float] {
        let asset = AVURLAsset(url: url)

        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else {
            return Array(repeating: 0.3, count: count)
        }

        do {
            let reader = try AVAssetReader(asset: asset)
            let outputSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]

            let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
            reader.add(output)

            guard reader.startReading() else {
                return Array(repeating: 0.3, count: count)
            }

            var allSamples: [Int16] = []
            let maxSamplesToRead = 44100 * 60 * 10  // Max 10 minutes of samples

            while let sampleBuffer = output.copyNextSampleBuffer() {
                guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }

                var length = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)

                if let data = dataPointer {
                    let sampleCount = length / MemoryLayout<Int16>.size
                    let int16Pointer = data.withMemoryRebound(to: Int16.self, capacity: sampleCount) { $0 }

                    for i in stride(from: 0, to: sampleCount, by: 2) {  // Skip every other sample for speed
                        allSamples.append(int16Pointer[i])
                        if allSamples.count >= maxSamplesToRead {
                            break
                        }
                    }
                }

                if allSamples.count >= maxSamplesToRead {
                    break
                }
            }

            reader.cancelReading()

            guard !allSamples.isEmpty else {
                return Array(repeating: 0.3, count: count)
            }

            // Downsample to requested count
            return downsample(samples: allSamples, to: count)
        } catch {
            return Array(repeating: 0.3, count: count)
        }
    }

    private func downsample(samples: [Int16], to targetCount: Int) -> [Float] {
        guard !samples.isEmpty else { return Array(repeating: 0.3, count: targetCount) }

        let chunkSize = max(1, samples.count / targetCount)
        var result: [Float] = []

        for i in 0..<targetCount {
            let start = i * chunkSize
            let end = min(start + chunkSize, samples.count)

            if start >= samples.count {
                result.append(0.1)
                continue
            }

            // Calculate RMS (root mean square) for this chunk
            var sum: Float = 0
            for j in start..<end {
                let normalized = Float(samples[j]) / Float(Int16.max)
                sum += normalized * normalized
            }
            let rms = sqrt(sum / Float(end - start))

            // Scale to 0.1-1.0 range for visual appeal
            let scaled = min(1.0, max(0.1, rms * 3.0))
            result.append(scaled)
        }

        return result
    }
}

struct WaveformBar: View {
    let amplitude: Float
    let color: Color
    let width: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(color)
            .frame(width: width, height: CGFloat(amplitude) * 40 + 2)
    }
}
