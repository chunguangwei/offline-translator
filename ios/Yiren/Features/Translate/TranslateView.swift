import PhotosUI
import SwiftUI

/// 翻译页 —— 与 Android 翻译 Tab 功能一致（文字/语音/拍照/选图翻译）。
struct TranslateView: View {
    @StateObject private var vm = TranslateViewModel()
    @FocusState private var editing: Bool
    @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 144
    @State private var showModels = false
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var shareImage: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !editing { header }

                    if vm.isModelMissing && !editing {
                        missingModelBanner
                    }

                    sourceCard
                    swapRow
                    targetCard

                    if let err = vm.errorMessage {
                        Text(err)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, editing ? 8 : 16)
                .readingWidth()
            }
            .clipped()
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 12) {
                    if editing {
                        Button { editing = false } label: {
                            Image(systemName: "keyboard.chevron.compact.down").toolbarHitArea()
                        }
                        .accessibilityLabel(zh ? "收起键盘" : "Dismiss keyboard")
                    }
                    actionButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .readingWidth()
                .background(.regularMaterial)
            }
            .scrollDismissesKeyboard(.interactively)
            // 点输入框外的空白处收起键盘（卡片/按钮自身交互不受影响）。
            .dismissKeyboardOnTap()
            .background(Color(.systemGroupedBackground))
            .onAppear { vm.refreshModel() }
            .sheet(isPresented: $showModels, onDismiss: { vm.refreshModel() }) {
                ModelsView(autoDownload: true)
            }
            .sheet(item: $shareImage) { img in
                ActivityView(items: [img])
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { image in
                    showCamera = false
                    if let image { vm.translateImage(image) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let ui = UIImage(data: data) {
                        vm.translateImage(ui)
                    }
                    photoItem = nil
                }
            }
        }
    }

    private var zh: Bool { PromptTemplates.isZhUi }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(zh ? "译人" : "Yiren")
                .font(.largeTitle.weight(.semibold))
            Text(zh ? "离线 AI 翻译 · 数据不出手机" : "Offline AI translation · On-device")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    /// 模型缺失：顶部内联横幅 + 「去下载」——与 Android 一致，不用弹窗压内容。
    private var missingModelBanner: some View {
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
    }

    private var sourceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Text(vm.sourceIsZh ? "中文" : "English")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.brandPrimary)
                Spacer()
                // 语音输入：录音 → 离线转写回填输入框（与 Android 翻译页一致）。
                if vm.isTranscribing {
                    ProgressView().controlSize(.small)
                    Text(zh ? "正在转写…" : "Transcribing…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if vm.isRecording {
                    Text(zh ? "正在聆听…" : "Listening…")
                        .font(.caption)
                        .foregroundStyle(Color.brandPrimary)
                    Button { Task { await vm.stopVoiceAndFill() } } label: {
                        Image(systemName: "stop.circle.fill")
                            .toolbarHitArea()
                            .accessibilityLabel(zh ? "停止录音" : "Stop recording")
                            .font(.title3)
                            .foregroundStyle(.red)
                    }
                } else {
                    // 清空输入与译文。
                    if !vm.input.isEmpty {
                        Button { vm.clear() } label: {
                            Image(systemName: "xmark.circle.fill")
                                .toolbarHitArea()
                                .accessibilityLabel(zh ? "清空内容" : "Clear text")
                                .foregroundStyle(.secondary)
                        }
                        .disabled(vm.isTranslating)
                    }
                    // 拍照翻译 / 选图翻译（识别图中文字逐行对照译出）。
                    Button { showCamera = true } label: {
                        Image(systemName: "camera.fill")
                            .toolbarHitArea()
                            .accessibilityLabel(zh ? "拍照翻译" : "Translate with camera")
                            .foregroundStyle(Color.brandPrimary)
                    }
                    .disabled(vm.isTranslating)
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Image(systemName: "photo")
                            .toolbarHitArea()
                            .accessibilityLabel(zh ? "选择图片" : "Choose photo")
                            .foregroundStyle(Color.brandPrimary)
                    }
                    .disabled(vm.isTranslating)
                    Button { Task { await vm.startVoice() } } label: {
                        Image(systemName: "mic.fill")
                            .toolbarHitArea()
                            .accessibilityLabel(zh ? "语音输入" : "Voice input")
                            .foregroundStyle(Color.brandPrimary)
                    }
                    .disabled(vm.isTranslating)
                }
            }
            TextEditor(text: $vm.input)
                .focused($editing)
                .frame(height: min(editorHeight, 220))
                .font(.body)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if vm.input.isEmpty {
                        Text(vm.sourceIsZh ? (zh ? "输入要翻译的中文…" : "Enter Chinese text…") : (zh ? "输入要翻译的英文…" : "Enter English text…"))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 5)
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var swapRow: some View {
        HStack {
            Spacer()
            Button {
                vm.swapDirection()
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .toolbarHitArea()
                    .background(Circle().fill(Color.actionFill))
            }
            .accessibilityLabel(zh ? "交换源语言和目标语言" : "Swap languages")
            .accessibilityValue(vm.sourceIsZh ? (zh ? "中文译英文" : "Chinese to English") : (zh ? "英文译中文" : "English to Chinese"))
            Spacer()
        }
    }

    private var targetCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Text(vm.sourceIsZh ? "English" : "中文")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.brandTertiary)
                Spacer()
                if !vm.output.isEmpty && !vm.isTranslating {
                    // 品牌分享卡片（渐变卡图 → 系统分享面板）。
                    Button {
                        shareImage = ShareCardView.render(
                            source: vm.input.trimmingCharacters(in: .whitespacesAndNewlines),
                            translated: vm.output.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .toolbarHitArea()
                            .accessibilityLabel(zh ? "分享译文" : "Share translation")
                            .font(.subheadline)
                            .foregroundStyle(Color.brandPrimary)
                    }
                }
            }
            Group {
                if vm.loadingModel {
                    Label(zh ? "正在加载模型，请稍等…" : "Loading model, please wait…", systemImage: "hourglass")
                        .foregroundStyle(.secondary)
                } else if vm.output.isEmpty && !vm.isTranslating {
                    Text(zh ? "译文将出现在这里" : "Translation appears here")
                        .foregroundStyle(.secondary)
                } else {
                    Text(vm.output)
                        .textSelection(.enabled)
                }
            }
            .font(.body)
            .frame(minHeight: 100, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var actionButton: some View {
        let disabled = !vm.isTranslating && vm.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let background = disabled ? Color(.systemFill) : Color.actionFill
        return Button {
            editing = false
            if vm.isTranslating { vm.stop() }
            else if vm.isModelMissing { showModels = true }
            else { vm.translate() }
        } label: {
            Text(vm.isTranslating ? (zh ? "停止" : "Stop") : (zh ? "翻译" : "Translate"))
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(vm.isTranslating ? Color.brandTertiary : background)
                )
                .foregroundStyle(disabled ? Color.secondary : Color.white)
        }
        .disabled(disabled)
    }
}
