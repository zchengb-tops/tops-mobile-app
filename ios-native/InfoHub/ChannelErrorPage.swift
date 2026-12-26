import SwiftUI

private extension Color {
    static let channelAction = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemOrange : UIColor(red: 0.73, green: 0.31, blue: 0, alpha: 1)
    })
}

struct ChannelErrorPage: View {
    let height: CGFloat
    let retry: () async -> Void
    @State private var retrying = false

    var body: some View {
        Button {
            guard !retrying else { return }
            retrying = true
            Task {
                await retry()
                retrying = false
            }
        } label: {
            VStack(spacing: 0) {
                Image("InfoHubLogo").resizable().scaledToFit()
                    .frame(width: 72, height: 72).accessibilityHidden(true)
                Text("Oops, 加载失败").channelText(20, weight: .medium)
                    .padding(.top, 12)
                if retrying {
                    ProgressView().accessibilityLabel("正在加载").padding(.top, 8)
                } else {
                    (Text("请检查网络或 ").foregroundStyle(.secondary)
                     + Text("点击重试").foregroundStyle(Color.channelAction).underline())
                        .channelText(14).padding(.top, 8)
                }
            }
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: max(240, height))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(retrying)
        .accessibilityLabel(retrying ? "正在加载" : "Oops, 加载失败，请检查网络或点击重试")
        .accessibilityIdentifier("channel-retry")
    }
}

struct ChannelRetryButton: View {
    var notice: String? = nil
    var identifier = "channel-retry"
    let retry: () async -> Void
    @State private var retrying = false

    var body: some View {
        Button {
            guard !retrying else { return }
            retrying = true
            Task {
                await retry()
                retrying = false
            }
        } label: {
            HStack(spacing: 6) {
                if let notice { Text(notice).foregroundStyle(.secondary) }
                if retrying {
                    ProgressView().controlSize(.small).accessibilityLabel("正在加载")
                } else {
                    Text("重新加载").foregroundStyle(Color.channelAction)
                }
            }
            .channelText(14).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(retrying).accessibilityIdentifier(identifier)
    }
}
