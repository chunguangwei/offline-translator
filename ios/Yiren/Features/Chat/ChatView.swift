import PhotosUI
import SwiftUI

/// 问答页 —— 对应 Android ChatScreen：会话抽屉/图片问答/语音输入/流式气泡。
struct ChatView: View {
    @StateObject private var vm = ChatViewModel()
    @FocusState private var composing: Bool
    @State private var input = ""
    @State private var showSessions = false
    @AppStorage("chatRole") private var chatRole = "default"
    @State private var photoItem: PhotosPickerItem?
    /// 全屏图片预览（UIImage 或文件路径）。
    @State private var previewImage: UIImage?
    /// 驱动消息列表刷新（SwiftData 手动 fetch 模式）。
    @State private var refreshTick = 0
    /// 模型缺失时顶部横幅 → 自动跳模型页下载。
    @State private var showModels = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if vm.isModelMissing {
                    HStack {
                        Text(zh ? "还没有可用的模型" : "No model available yet")
                            .font(.subheadline)
                        Spacer()
                        Button(zh ? "去下载" : "Download") { showModels = true }
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.brandPrimary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                }
                messageList
                if let err = vm.errorMessage {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 2)
                }
                if vm.isRecording || vm.isTranscribing {
                    voiceIndicator
                }
                if let img = vm.attachedImage {
                    attachedPreview(img)
                }
                inputBar
            }
            .readingWidth()
            .navigationTitle(zh ? "问答" : "Q&A")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    // 角色预设菜单（默认助手/翻译官/语法老师/写作润色/口语陪练）。
                    Menu {
                        ForEach(PromptTemplates.chatRoles, id: \.self) { id in
                            Button {
                                // 切角色 = 换人设：有历史就自动开新会话，避免旧角色语气带偏；
                                // 空会话原地生效。
                                if chatRole != id {
                                    chatRole = id
                                    if !vm.messages.isEmpty { vm.startNewSession() }
                                }
                            } label: {
                                if id == chatRole {
                                    Label(PromptTemplates.roleLabel(id), systemImage: "checkmark")
                                } else {
                                    Text(PromptTemplates.roleLabel(id))
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "theatermasks")
                            .foregroundStyle(chatRole == "default" ? Color.primary : Color.brandPrimary)
                    }
                    .accessibilityLabel(zh ? "选择角色" : "Choose role")
                    Button { showSessions = true } label: { Image(systemName: "clock.arrow.circlepath") }
                        .accessibilityLabel(zh ? "历史会话" : "Previous chats")
                    Button {
                        vm.startNewSession()
                        refreshTick += 1
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel(zh ? "新建会话" : "New chat")
                }
            }
            .sheet(isPresented: $showSessions) { sessionsSheet }
            .sheet(isPresented: $showModels, onDismiss: { vm.refreshModel() }) {
                ModelsView(autoDownload: true)
            }
            .onAppear { vm.refreshModel() }
            .fullScreenCover(item: $previewImage) { img in
                FullImageViewer(image: img) { previewImage = nil }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let ui = UIImage(data: data) {
                        vm.attachImage(ui)
                    }
                    photoItem = nil
                }
            }
        }
    }

    private var zh: Bool { PromptTemplates.isZhUi }

    // MARK: 消息列表（贴底滚动）

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if vm.messages.isEmpty && input.isEmpty && vm.attachedImage == nil && !vm.isGenerating {
                        let example = zh ? "如何用英语礼貌地改约时间？" : "How can I politely reschedule a meeting?"
                        Button {
                            input = example
                            composing = true
                        } label: {
                            Label(example, systemImage: "text.bubble")
                                .multilineTextAlignment(.leading)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                    ForEach(vm.messages, id: \.persistentModelID) { msg in
                        MessageBubble(msg: msg) { img in previewImage = img }
                    }
                    if vm.isGenerating || !vm.streamingContent.isEmpty {
                        StreamingBubble(content: vm.streamingContent)
                    }
                    Color.clear.frame(height: 8).id("bottom")
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
            }
            // 下滑跟手收起键盘 + 点消息区空白收起（气泡图等子视图点击不受影响）。
            .scrollDismissesKeyboard(.interactively)
            .dismissKeyboardOnTap()
            .onChange(of: vm.streamingContent) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            .onChange(of: vm.messages.count) { _, _ in
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    // MARK: 语音指示

    private var voiceIndicator: some View {
        HStack(spacing: 4) {
            if vm.isTranscribing {
                ProgressView().controlSize(.small)
                Text(zh ? "正在转写…" : "Transcribing…")
                    .font(.caption)
                    .foregroundStyle(Color.brandPrimary)
            } else {
                Image(systemName: "waveform")
                    .foregroundStyle(Color.brandPrimary)
                Text(zh ? "正在聆听…" : "Listening…")
                    .font(.caption)
                    .foregroundStyle(Color.brandPrimary)
                WaveBars(amplitudes: AudioRecorder.shared.amplitudes)
                    .frame(height: 22)
                // 转写语言切换：中文界面下也能转写英文语音（与 Android 一致）。
                Picker("", selection: $vm.voiceLang) {
                    Text("中").tag(ChatVoiceLang.zh)
                    Text("EN").tag(ChatVoiceLang.en)
                }
                .pickerStyle(.segmented)
                .frame(width: 96)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func attachedPreview(_ img: UIImage) -> some View {
        HStack {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .onTapGesture { previewImage = img }
            Button { vm.clearImage() } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    // MARK: 输入条

    private var inputBar: some View {
        HStack(spacing: 2) {
            if !vm.isGenerating && !vm.isRecording && !vm.isTranscribing {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                        .toolbarHitArea()
                        .accessibilityLabel(zh ? "选择图片" : "Choose photo")
                        .foregroundStyle(Color.brandPrimary)
                }
            }
            TextField(zh ? "输入问题…" : "Ask a question…", text: $input, axis: .vertical)
                .focused($composing)
                .lineLimit(1...4)
                .textFieldStyle(.plain)
            if vm.isGenerating {
                Button {
                    vm.stop()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .toolbarHitArea()
                        .accessibilityLabel(zh ? "停止" : "Stop")
                        .font(.title2)
                        .foregroundStyle(Color.brandPrimary)
                }
            } else if vm.isTranscribing {
                ProgressView().controlSize(.small)
            } else if vm.isRecording {
                Button {
                    Task {
                        let text = await vm.stopVoiceAndTranscribe()
                        if !text.isEmpty { input = text } // 回填输入框，用户确认再发
                    }
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .toolbarHitArea()
                        .accessibilityLabel(zh ? "停止" : "Stop")
                        .font(.title2)
                        .foregroundStyle(.red)
                }
            } else {
                // 麦克风空闲时始终显示（含已附图时）。
                Button { Task { await vm.startVoice() } } label: {
                    Image(systemName: "mic.fill").foregroundStyle(Color.brandPrimary)
                        .toolbarHitArea()
                        .accessibilityLabel(zh ? "语音输入" : "Voice input")
                }
                if !input.trimmingCharacters(in: .whitespaces).isEmpty || vm.attachedImage != nil {
                    Button {
                        let text = input
                        input = ""
                        vm.send(text)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .toolbarHitArea()
                            .accessibilityLabel(zh ? "发送" : "Send")
                            .font(.title2)
                            .foregroundStyle(Color.brandPrimary)
                    }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    // MARK: 会话抽屉

    private var sessionsSheet: some View {
        NavigationStack {
            List {
                let list = vm.sessions()
                if list.isEmpty {
                    Text(zh ? "还没有会话" : "No sessions yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(list, id: \.id) { s in
                        Button {
                            vm.openSession(s.id)
                            refreshTick += 1
                            showSessions = false
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title.isEmpty ? (zh ? "未命名会话" : "Untitled") : s.title)
                                    .foregroundStyle(s.id == vm.sessionId ? Color.brandPrimary : .primary)
                                    .fontWeight(s.id == vm.sessionId ? .semibold : .regular)
                                Text(s.updatedAt.formatted(date: .numeric, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                vm.deleteSession(s.id)
                                refreshTick += 1
                            } label: { Label(zh ? "删除" : "Delete", systemImage: "trash") }
                        }
                    }
                }
            }
            .navigationTitle(zh ? "会话" : "Sessions")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDetents([.medium, .large])
        }
    }
}

// MARK: - 组件

extension UIImage: @retroactive Identifiable {
    public var id: ObjectIdentifier { ObjectIdentifier(self) }
}

/// 气泡图片解码缓存（路径 → UIImage）：流式重渲染高频，避免每帧磁盘解码。
private let bubbleImageCache = NSCache<NSString, UIImage>()

private func cachedBubbleImage(_ path: String) -> UIImage? {
    if let hit = bubbleImageCache.object(forKey: path as NSString) { return hit }
    guard let img = UIImage(contentsOfFile: path) else { return nil }
    bubbleImageCache.setObject(img, forKey: path as NSString)
    return img
}

private struct MessageBubble: View {
    let msg: ChatMessage
    let onImageTap: (UIImage) -> Void
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        HStack {
            if msg.role == "user" { Spacer(minLength: 48) }
            VStack(alignment: msg.role == "user" ? .trailing : .leading, spacing: 6) {
                if let path = msg.imagePath, let ui = cachedBubbleImage(path) {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: hSize == .regular ? 320 : 200, maxHeight: hSize == .regular ? 380 : 240)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .onTapGesture { onImageTap(ui) }
                }
                if !msg.content.isEmpty {
                    Text(rendered(msg.content))
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                msg.role == "user" ? Color.actionFill : Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .foregroundStyle(msg.role == "user" ? .white : Color.primary)
            if msg.role != "user" { Spacer(minLength: 48) }
        }
    }

    private func rendered(_ s: String) -> AttributedString {
        (try? AttributedString(
            markdown: s,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(s)
    }
}

private struct StreamingBubble: View {
    let content: String

    var body: some View {
        HStack {
            Group {
                if content.isEmpty {
                    ProgressView().controlSize(.small)
                } else {
                    Text(content)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            Spacer(minLength: 48)
        }
    }
}

/// 全屏图片预览：暗底适配屏幕，点任意处关闭。
struct FullImageViewer: View {
    let image: UIImage
    let onDismiss: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.95).ignoresSafeArea()
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(8)
            Button { onDismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.top, 8)
            .padding(.trailing, 16)
        }
        .onTapGesture { onDismiss() }
    }
}

/// 简易波形条。
private struct WaveBars: View {
    let amplitudes: [Float]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(Array(amplitudes.suffix(24).enumerated()), id: \.offset) { _, a in
                Capsule()
                    .fill(Color.brandPrimary)
                    .frame(width: 3, height: max(3, CGFloat(a) * 22))
            }
        }
    }
}
