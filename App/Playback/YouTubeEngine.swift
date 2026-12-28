import UIKit
import WebKit

/// Plays videos in YouTube's own embedded player. The video stays visible while it plays,
/// as YouTube requires, so this engine never plays with the screen locked.
@MainActor
final class YouTubeEngine: NSObject, PlaybackEngine, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    var onEvent: ((EngineEvent) -> Void)?
    let maxSpeed = 2.0
    let webView: WKWebView

    private var isPageReady = false
    private var waiting: EngineRequest?

    override init() {
        let setup = WKWebViewConfiguration()
        setup.allowsInlineMediaPlayback = true
        setup.allowsPictureInPictureMediaPlayback = true
        setup.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 356, height: 200), configuration: setup)
        super.init()
        setup.userContentController.add(self, name: "player")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .black
    }

    func load(_ request: EngineRequest) {
        onEvent?(.buffering(true))
        guard isPageReady else {
            let isLoading = waiting != nil
            waiting = request
            if !isLoading { loadPage() }
            return
        }
        send(request)
    }

    private func loadPage() {
        // YouTube identifies the app by this address and refuses to play without it (error 153).
        let id = (Bundle.main.bundleIdentifier ?? "com.zainmu.mypod").lowercased()
        webView.loadHTMLString(Self.page, baseURL: URL(string: "https://\(id)"))
    }

    private func send(_ request: EngineRequest) {
        guard let id = request.videoID, YouTubeLink.isVideoID(id) else { return }
        run("start('\(id)', \(request.start), \(request.speed), \(request.autoplay))")
    }

    func play() { run("player.playVideo()") }
    func pause() { run("player.pauseVideo()") }
    func seek(to time: Double) { run("player.seekTo(\(time), true)") }
    func setSpeed(_ speed: Double) { run("setSpeed(\(speed))") }
    /// iOS leaves the volume of web videos to the side buttons.
    func setVolume(_ volume: Float) {}

    func unload() {
        waiting = nil
        run("player.stopVideo()")
    }

    private func run(_ script: String) {
        guard isPageReady else { return }
        webView.evaluateJavaScript(script + "; null")
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        let value = (body["value"] as? NSNumber)?.doubleValue ?? 0
        switch kind {
        case "ready":
            isPageReady = true
            if let request = waiting { waiting = nil; send(request) }
        case "time": onEvent?(.time(value))
        case "duration": if value > 0 { onEvent?(.duration(value)) }
        case "state":
            switch Int(value) {
            case 0: onEvent?(.buffering(false)); onEvent?(.ended)
            case 1: onEvent?(.buffering(false)); onEvent?(.playing(true))
            case 2, 5: onEvent?(.buffering(false)); onEvent?(.playing(false))
            case 3: onEvent?(.buffering(true))
            default: onEvent?(.buffering(false))
            }
        case "error":
            onEvent?(.buffering(false))
            onEvent?(.failed(Self.explain(Int(value))))
        default: break
        }
    }

    private static func explain(_ code: Int) -> String {
        switch code {
        case 100: "هذا الفيديو محذوف أو خاص."
        case 101, 150: "صاحب هذا الفيديو لا يسمح بتشغيله خارج موقع YouTube."
        case -1: "تعذّر الاتصال بـ YouTube. تحقّق من الإنترنت ثم حاول مجددًا."
        default: "تعذّر تشغيل هذا الفيديو (رمز YouTube: \(code))."
        }
    }

    // MARK: Web view

    /// iOS ends the page's process when memory runs low.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isPageReady = false
        onEvent?(.playing(false))
        onEvent?(.failed("أوقف النظام مشغّل YouTube لتوفير الذاكرة. اضغط تشغيل للمتابعة."))
    }

    /// Links inside the player, such as its logo, open in Safari or the YouTube app.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }
        return nil
    }

    static let page = """
    <!doctype html><html><head>
    <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
    <meta name="referrer" content="strict-origin-when-cross-origin">
    <style>html, body { margin: 0; height: 100%; background: #000; overflow: hidden }
    #player { position: absolute; inset: 0; width: 100%; height: 100%; border: 0 }</style>
    </head><body><div id="player"></div><script>
    var player, speed = 1, lastDuration = 0;
    function post(kind, value) {
      var target = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.player;
      if (target) target.postMessage({ kind: kind, value: value });
      else (window.posted = window.posted || []).push([kind, value]);
    }
    function onYouTubeIframeAPIReady() {
      player = new YT.Player('player', {
        width: '100%', height: '100%',
        playerVars: { playsinline: 1, rel: 0, hl: 'ar', origin: location.origin, widget_referrer: location.origin },
        events: {
          onReady: function () { post('ready', 1); },
          onStateChange: function (e) { report(); if (e.data === 1) setSpeed(speed); post('state', e.data); },
          onAutoplayBlocked: function () { post('state', 2); },
          onError: function (e) { post('error', e.data); }
        }
      });
    }
    function report() {
      if (!player || !player.getDuration) return;
      var d = player.getDuration();
      if (d && d !== lastDuration) { lastDuration = d; post('duration', d); }
    }
    function start(id, at, rate, autoplay) {
      speed = rate; lastDuration = 0;
      var what = { videoId: id, startSeconds: at };
      if (autoplay) player.loadVideoById(what); else player.cueVideoById(what);
    }
    function setSpeed(rate) { speed = rate; if (player.getPlaybackRate() !== rate) player.setPlaybackRate(rate); }
    setInterval(function () {
      if (player && player.getPlayerState && player.getPlayerState() === 1) { report(); post('time', player.getCurrentTime()); }
    }, 500);
    var api = document.createElement('script');
    api.src = 'https://www.youtube.com/iframe_api';
    api.onerror = function () { post('error', -1); };
    document.head.appendChild(api);
    </script></body></html>
    """
}
