import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct IslandBundle: WidgetBundle {
    var body: some Widget { PlaybackLiveActivity() }
}

struct PlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlaybackAttributes.self) { context in
            LockScreenCard(state: context.isStale ? context.state.halted : context.state)
                .environment(\.layoutDirection, .rightToLeft)
                .activityBackgroundTint(.black.opacity(0.45))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.isStale ? context.state.halted : context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Thumbnail(data: state.cover, side: 48).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) { SleepBadge(state: state).padding(.trailing, 4) }
                DynamicIslandExpandedRegion(.center) { Titles(state: state).environment(\.layoutDirection, .rightToLeft) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        PositionBar(state: state)
                        Controls(state: state)
                    }
                    .padding(.top, 6)
                }
            } compactLeading: {
                Thumbnail(data: state.cover, side: 24).padding(.leading, 4)
            } compactTrailing: {
                if let span = state.sleepSpan {
                    HStack(spacing: 3) {
                        Image(systemName: "moon.fill").font(.caption2)
                        Text(timerInterval: span, countsDown: true).monospacedDigit().font(.caption.weight(.semibold))
                            .lineLimit(1).frame(width: 42).multilineTextAlignment(.trailing)
                    }
                    .foregroundStyle(.orange)
                } else if let span = state.span {
                    Text(timerInterval: Date.now...max(span.upperBound, .now), countsDown: true).monospacedDigit().font(.caption.weight(.semibold))
                        .lineLimit(1).frame(width: 48).multilineTextAlignment(.trailing).foregroundStyle(.orange)
                } else {
                    Image(systemName: state.isPlaying ? "waveform" : "pause.fill").foregroundStyle(.orange)
                }
            } minimal: {
                if state.sleepSpan != nil { Image(systemName: "moon.fill").foregroundStyle(.orange) } else { Thumbnail(data: state.cover, side: 22) }
            }
            .keylineTint(.orange)
        }
    }
}

private struct LockScreenCard: View {
    let state: PlaybackAttributes.ContentState
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Thumbnail(data: state.cover, side: 48)
                Titles(state: state)
                Spacer(minLength: 0)
                SleepBadge(state: state)
            }
            PositionBar(state: state)
            Controls(state: state)
        }
        .padding(16).foregroundStyle(.white)
    }
}

private struct Titles: View {
    let state: PlaybackAttributes.ContentState
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            if !state.subtitle.isEmpty { Text(state.subtitle).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Thumbnail: View {
    let data: Data?
    let side: CGFloat
    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill() }
            else { ZStack { Color.orange; Image(systemName: "waveform").font(.system(size: side * 0.45, weight: .bold)).foregroundStyle(.white) } }
        }
        .frame(width: side, height: side).clipShape(.rect(cornerRadius: side * 0.24, style: .continuous))
    }
}

/// Time left on the sleep timer. A tap adds ten minutes.
private struct SleepBadge: View {
    let state: PlaybackAttributes.ContentState
    var body: some View {
        if let span = state.sleepSpan {
            Button(intent: MoreSleepIntent()) {
                VStack(spacing: 2) {
                    // A running clock asks for all the width it can get, so its width is fixed.
                    Text(timerInterval: span, countsDown: true).font(.callout.weight(.semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6).multilineTextAlignment(.center).frame(width: 58)
                    HStack(spacing: 3) { Image(systemName: "moon.fill"); Text("+10 د") }.font(.caption2)
                }
                .foregroundStyle(.orange)
            }
            .buttonStyle(.plain).accessibilityLabel("تمديد مؤقت النوم 10 دقائق")
        } else if state.sleepNote != nil || state.sleepEnd != nil {
            Image(systemName: "moon.fill").foregroundStyle(.orange).accessibilityLabel("مؤقت النوم \(state.sleepNote ?? "")")
        }
    }
}

/// Moves by itself while playing, because the system counts the time.
private struct PositionBar: View {
    let state: PlaybackAttributes.ContentState
    var body: some View {
        Group {
            if let span = state.span { ProgressView(timerInterval: span, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() } }
            else { ProgressView(value: state.progress) }
        }
        .progressViewStyle(.linear).tint(.orange).environment(\.layoutDirection, .leftToRight)
    }
}

private struct Controls: View {
    let state: PlaybackAttributes.ContentState
    var body: some View {
        HStack(spacing: 40) {
            Button(intent: SkipBackIntent()) { Image(systemName: symbol("gobackward", state.skipBack)).font(.title3) }.accessibilityLabel("رجوع")
            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill").font(.title).frame(width: 44)
            }
            .accessibilityLabel(state.isPlaying ? "إيقاف مؤقت" : "تشغيل")
            Button(intent: SkipForwardIntent()) { Image(systemName: symbol("goforward", state.skipForward)).font(.title3) }.accessibilityLabel("تقديم")
        }
        .buttonStyle(.plain).foregroundStyle(.white).environment(\.layoutDirection, .leftToRight)
    }

    private func symbol(_ base: String, _ seconds: Int) -> String {
        [5, 10, 15, 30, 45, 60].contains(seconds) ? "\(base).\(seconds)" : base
    }
}
