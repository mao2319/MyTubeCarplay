import AVFoundation
import Combine
import MediaPlayer
import UIKit

/// Reproductor de radio por internet con ecualizador y controles del sistema / CarPlay.
@MainActor
final class RadioPlayer: ObservableObject {
    static let shared = RadioPlayer()

    @Published private(set) var current: RadioStation?
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = false
    /// false si el stream (p. ej. HLS) no permite aplicar el ecualizador.
    @Published private(set) var equalizerActive = false

    private let player = AVPlayer()
    private var equalizer: BiquadEqualizer?
    private var statusObservation: NSKeyValueObservation?
    private var cancellables = Set<AnyCancellable>()
    private var artwork: MPMediaItemArtwork?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.isPlaying = status == .playing
                self?.isBuffering = status == .waitingToPlayAtSpecifiedRate
                self?.updateNowPlaying()
            }
            .store(in: &cancellables)

        AppSettings.shared.$equalizer
            .sink { [weak self] settings in self?.equalizer?.update(settings) }
            .store(in: &cancellables)

        configureRemoteCommands()
    }

    func play(_ station: RadioStation) {
        guard let url = station.streamURL else { return }
        WebPlayback.shared.pause()
        AudioSessionManager.activate()

        let item = AVPlayerItem(url: url)
        let eq = BiquadEqualizer(settings: AppSettings.shared.equalizer)
        equalizer = eq
        equalizerActive = false
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .readyToPlay else { return }
            Task { @MainActor in self?.attach(eq, to: item) }
        }

        current = station
        artwork = nil
        player.replaceCurrentItem(with: item)
        player.play()
        updateNowPlaying()
        loadArtwork(for: station)
        Task { await RadioBrowserClient.shared.countClick(station) }
    }

    func togglePlayPause() {
        guard current != nil else { return }
        isPlaying ? pause() : resume()
    }

    func resume() {
        WebPlayback.shared.pause()
        AudioSessionManager.activate()
        player.play()
    }

    func pause() {
        player.pause()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        current = nil
        equalizer = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func attach(_ eq: BiquadEqualizer, to item: AVPlayerItem) {
        guard item.audioMix == nil,
              let track = item.tracks.compactMap(\.assetTrack).first(where: { $0.mediaType == .audio }),
              let tap = AudioTapFactory.makeTap(equalizer: eq) else { return }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        item.audioMix = mix
        equalizerActive = true
    }

    // MARK: - Now Playing / controles remotos

    private func updateNowPlaying() {
        guard let current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: current.name,
            MPMediaItemPropertyArtist: current.subtitle.isEmpty ? (current.country ?? "Radio") : current.subtitle,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    private func loadArtwork(for station: RadioStation) {
        Task {
            guard let image = await IconProvider.shared.image(from: station.faviconURL),
                  current?.id == station.id else { return }
            artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            updateNowPlaying()
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.stop() }
            return .success
        }
    }
}
