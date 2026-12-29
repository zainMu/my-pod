import Foundation

enum EngineEvent: Equatable {
    case time(Double)
    case duration(Double)
    case playing(Bool)
    case buffering(Bool)
    case ended
    case failed(String)
}

struct EngineRequest {
    var url: URL
    var start: Double = 0
    var speed: Double = 1
    var isMusic = false
    var autoplay = true
}

/// What `Player` tells to play: `AudioEngine`, or a stand-in when testing.
@MainActor
protocol PlaybackEngine: AnyObject {
    var onEvent: ((EngineEvent) -> Void)? { get set }
    var maxSpeed: Double { get }
    func load(_ request: EngineRequest)
    func play()
    func pause()
    func seek(to time: Double)
    func setSpeed(_ speed: Double)
    func setVolume(_ volume: Float)
    func unload()
}
