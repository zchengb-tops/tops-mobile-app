import SwiftUI

struct OverviewEditorButton: View {
    @Environment(AppStore.self) private var store
    @State private var presented = false

    var body: some View {
        Button { presented = true } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.body.weight(.medium))
                .frame(width: 44, height: 44).contentShape(Circle())
                .overlay(alignment: .topTrailing) {
                    if store.overview.issue != nil {
                        Image(systemName: "exclamationmark.circle.fill").font(.caption).foregroundStyle(.orange)
                    }
                }
        }.buttonStyle(.plain)
            .accessibilityLabel("个性化总览")
            .accessibilityIdentifier("overview-edit")
            .sheet(isPresented: $presented) {
                OverviewEditor(settings: store.overviewSettings)
                    .environment(\.appFooterHeight, 0)
                    .presentationDragIndicator(.visible)
            }
    }
}

private struct OverviewEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft: OverviewSettings
    @State private var expanded = Set<OverviewSection>()
    @State private var preview = false
    @State private var saveError: String?

    init(settings: OverviewSettings) {
        _draft = State(initialValue: settings)
    }

    var body: some View {
        NavigationStack {
            Group {
                if preview {
                    ScrollView {
                        FeaturedContent(settings: draft, isPreview: true)
                            .allowsHitTesting(false)
                            .accessibilityRespondsToUserInteraction(false)
                    }.accessibilityIdentifier("overview-preview")
                } else {
                    editor
                }
            }
            .navigationTitle(preview ? "总览预览" : "个性化总览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("overview-cancel")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(preview ? "继续编辑" : "预览", systemImage: preview ? "slider.horizontal.3" : "eye") {
                        preview.toggle()
                    }.labelStyle(.iconOnly).accessibilityIdentifier("overview-toggle-preview")
                    Button("保存", systemImage: "checkmark") { save() }
                        .labelStyle(.iconOnly)
                        .disabled(draft == store.overviewSettings || !draft.hasSelection(in: store.channels))
                        .accessibilityIdentifier("overview-save")
                }
            }
            .onChange(of: store.overview.owner) { _, _ in dismiss() }
            .onChange(of: store.overviewSettings) { previous, current in
                if draft == previous { draft = current }
            }
        }
    }

    private var editor: some View {
        let count = draft.order.reduce(0) { $0 + draft.visibleChannels(in: $1, catalog: store.channels).count }
        return List {
            if let issue = store.overview.issue { syncActions(issue) }
            Section {
                Toggle("显示区块标题", isOn: $draft.showSectionTitles)
                    .accessibilityIdentifier("overview-titles")
            }
            Section {
                ForEach(draft.order) { section in
                    topic(section, totalSelected: count)
                }
                .onMove { offsets, destination in
                    draft.order.move(fromOffsets: offsets, toOffset: destination)
                }
            } header: {
                Text("内容与顺序")
            } footer: {
                if count == 0 { Text("请至少保留一个可用频道。") }
            }
            Section {
                Button {
                    draft = store.defaultOverviewSettings
                    saveError = nil
                } label: {
                    HStack {
                        Image(systemName: "arrow.counterclockwise")
                        Text("恢复默认")
                    }
                }.disabled(draft == store.defaultOverviewSettings).accessibilityIdentifier("overview-reset")
                if let saveError { Text(saveError).font(.footnote).foregroundStyle(.red) }
            }
        }
        .environment(\.editMode, .constant(.active))
        .accessibilityIdentifier("overview-editor")
    }

    private func topic(_ section: OverviewSection, totalSelected: Int) -> some View {
        let channels = section.channels(in: store.channels)
        let selected = draft.visibleChannels(in: section, catalog: store.channels).count
        let visible = !draft.hidden.contains(section)
        let open = expanded.contains(section)
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button { draft.setVisible(!visible, section: section) } label: {
                    Image(systemName: visible ? "checkmark.circle.fill" : "circle")
                        .font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(visible && selected > 0 && selected == totalSelected)
                .accessibilityLabel("显示\(section.rawValue)")
                .accessibilityAddTraits(visible ? .isSelected : [])
                .accessibilityIdentifier("overview-visible-\(section.id)")
                Button {
                    if open { expanded.remove(section) } else { expanded.insert(section) }
                } label: {
                    HStack(spacing: 6) {
                        Text(section.rawValue).font(.body.weight(.medium))
                        Spacer(minLength: 0)
                        Text(visible ? "\(selected)" : "已隐藏").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel("\(open ? "收起" : "展开")\(section.rawValue)")
                    .accessibilityValue(visible ? "\(selected) 个频道" : "已隐藏")
                    .accessibilityIdentifier("overview-expand-\(section.id)")
            }
            if open {
                if channels.isEmpty {
                    Text("暂无频道").font(.footnote).foregroundStyle(.secondary).frame(minHeight: 44)
                }
                ForEach(channels) { channel in
                    let checked = draft.includes(channel)
                    Button { draft.setVisible(!checked, channel: channel) } label: {
                        HStack(spacing: 10) {
                            ChannelIcon(channel: channel).frame(width: 20, height: 20)
                            Text(channel.title).font(.subheadline)
                            Spacer(minLength: 0)
                            if !channel.availableInOverview {
                                Text("未启用").font(.caption).foregroundStyle(.secondary)
                            } else if checked {
                                Image(systemName: "checkmark").font(.subheadline.weight(.medium))
                            }
                        }.padding(.leading, 48).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .disabled(!visible || !channel.availableInOverview || (checked && totalSelected == 1))
                        .accessibilityAddTraits(checked ? .isSelected : [])
                        .accessibilityIdentifier("overview-channel-\(channel.id)")
                }
            }
        }.listRowInsets(EdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 10))
    }

    @ViewBuilder private func syncActions(_ issue: OverviewPreferences.Issue) -> some View {
        Section {
            switch issue {
            case .failed:
                Button("总览同步失败，重试") { store.syncOverview() }
            case .conflict(_, let version):
                Text("本机与云端的总览不同，请选择要保留的版本。").font(.footnote)
                Button("保留本机") { store.syncOverview(keepLocalVersion: version) }
                Button("使用云端") {
                    do {
                        try store.overview.useCloudCopy()
                        draft = store.overviewSettings
                    } catch { saveError = error.localizedDescription }
                }
            }
        }.disabled(draft != store.overviewSettings)
    }

    private func save() {
        guard draft.hasSelection(in: store.channels) else { return }
        do {
            try store.overview.save(draft)
            store.syncOverview()
            dismiss()
        } catch { saveError = error.localizedDescription }
    }
}
