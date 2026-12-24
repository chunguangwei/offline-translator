package com.offlinetranslator.app.feature.translate

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.horizontalScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Clear
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.Image
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.PhotoCamera
import androidx.compose.material.icons.rounded.Share
import androidx.compose.material.icons.rounded.Stop
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.SwapVert
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.offlinetranslator.app.R

/**
 * Translate screen — Doubao-style redesign.
 *
 * Two stacked translucent cards (Source / Target) with a centered swap button
 * sitting between them. The Source card is neutral surface; the Target card is
 * tinted with a primary→tertiary gradient so the result reads as the "AI"
 * side at a glance. Each card has:
 *   - A small color-bar + label header (原文 / 译文) for quick role recognition
 *   - Body text styled at 18sp with comfortable line-height
 *   - Footer action bar (paste/clear on input, copy on output)
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TranslateScreen(
    padding: PaddingValues,
    onOpenModels: () -> Unit = {},
    vm: TranslateViewModel = hiltViewModel(),
) {
    val ui by vm.ui.collectAsStateWithLifecycle()
    val ctx = LocalContext.current
    val keyboard = LocalSoftwareKeyboardController.current
    val snackbarHost = remember { SnackbarHostState() }

    LaunchedEffect(ui.error) { ui.error?.let { snackbarHost.showSnackbar(it) } }
    // 进入/返回翻译页时预热引擎并刷新「模型缺失」状态（下载完返回即清掉横幅）。
    LaunchedEffect(Unit) { vm.refreshModel() }

    val micPermLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted -> if (granted) vm.startVoiceInput() }

    fun onMicClick() {
        when {
            ui.isRecording -> vm.stopVoiceInput()
            ContextCompat.checkSelfPermission(ctx, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED -> vm.startVoiceInput()
            else -> micPermLauncher.launch(Manifest.permission.RECORD_AUDIO)
        }
    }

    // ── 拍照/选图翻译：识别图中文字逐行对照译出，结果流式进译文卡。 ──
    var cameraUri by remember { mutableStateOf<android.net.Uri?>(null) }
    fun newCameraUri(): android.net.Uri {
        val dir = java.io.File(ctx.cacheDir, "camera").apply { mkdirs() }
        val f = java.io.File(dir, "capture_${System.currentTimeMillis()}.jpg")
        return androidx.core.content.FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", f)
    }
    val galleryPicker = rememberLauncherForActivityResult(
        ActivityResultContracts.PickVisualMedia()
    ) { uri -> uri?.let(vm::translateImage) }
    val cameraLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.TakePicture()
    ) { ok -> if (ok) cameraUri?.let(vm::translateImage) }
    val cameraPermLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        if (granted) {
            newCameraUri().also { cameraUri = it; cameraLauncher.launch(it) }
        }
    }
    fun onCameraClick() {
        if (ContextCompat.checkSelfPermission(ctx, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            newCameraUri().also { cameraUri = it; cameraLauncher.launch(it) }
        } else {
            cameraPermLauncher.launch(Manifest.permission.CAMERA)
        }
    }
    fun onGalleryClick() {
        galleryPicker.launch(
            androidx.activity.result.PickVisualMediaRequest(
                ActivityResultContracts.PickVisualMedia.ImageOnly
            )
        )
    }

    // consumeWindowInsets + imePadding：键盘弹起时内容收缩上移（而非系统整窗平移
    // 把内容顶进状态栏），与问答页一致。
    BoxWithConstraints(
        modifier = Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).imePadding(),
    ) {
        // Preserve the editor across IME changes. Reserve space for the action
        // before measuring the cards, even on short or split-screen windows.
        val editing = WindowInsets.isImeVisible
        val compact = maxHeight < 680.dp
        val wide = maxWidth >= 720.dp && maxHeight >= 310.dp
        val fontScale = LocalDensity.current.fontScale.coerceAtLeast(1f)
        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .widthIn(max = 1240.dp)
                .fillMaxSize()
                .padding(horizontal = 16.dp, vertical = if (compact) 8.dp else 16.dp),
        ) {
            if (!editing) {
                // Title — 标题/副标题。模型下载入口已移到「设置」Tab + 缺失横幅，不再放右上角。
                if (!compact) Column(modifier = Modifier.fillMaxWidth().padding(top = 12.dp)) {
                    Text(
                        text = stringResource(R.string.translate_title),
                        style = MaterialTheme.typography.headlineMedium.copy(
                            fontWeight = FontWeight.SemiBold,
                            letterSpacing = 0.sp,
                        ),
                        modifier = Modifier.padding(bottom = 4.dp),
                    )
                    Text(
                        text = stringResource(R.string.translate_subtitle),
                        style = MaterialTheme.typography.bodyMedium.copy(
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        ),
                    )
                }

                // 模型缺失：顶部内联横幅（不遮挡下方内容），带「去下载」按钮。
                if (ui.isModelMissing) {
                    if (!compact) Spacer(Modifier.height(12.dp))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f))
                            .padding(start = 14.dp, end = 4.dp, top = 4.dp, bottom = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = stringResource(R.string.translate_need_model),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.weight(1f),
                        )
                        TextButton(onClick = onOpenModels) {
                            Text(
                                stringResource(R.string.translate_go_download),
                                color = MaterialTheme.colorScheme.primary,
                                fontWeight = FontWeight.SemiBold,
                            )
                        }
                    }
                }

                if (!compact || ui.isModelMissing) Spacer(Modifier.height(if (compact) 8.dp else 20.dp))
            }
            BoxWithConstraints(Modifier.fillMaxWidth().weight(1f)) {
                // Keep three lines when typing and at least one line per card
                // otherwise. Only scroll the stack when it cannot fit.
                val minCard = 96.dp + (if (editing) 104.dp else 56.dp) * fontScale
                val minStack = if (wide || editing) minCard else minCard * 2 + 14.dp
                // Keep the same editor node and input connection while resizing.
                val card = when {
                    wide -> Modifier.width((maxWidth - 32.dp) / 2).fillMaxSize()
                    editing -> Modifier.fillMaxSize()
                    else -> Modifier.fillMaxWidth().height((maxOf(maxHeight, minStack) - 14.dp) / 2)
                }
                Box(
                    Modifier.fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .height(maxOf(maxHeight, minStack)),
                ) {
                    // Source card
                    SourceCard(
                        modifier = card.align(Alignment.TopStart),
                        lang = ui.source,
                        text = ui.input,
                        onTextChange = vm::setInput,
                        isRecording = ui.isRecording,
                        isTranscribing = ui.isTranscribing,
                        onMic = { onMicClick() },
                        onCamera = { onCameraClick() },
                        onGallery = { onGalleryClick() },
                        onPaste = {
                            val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                            val t = cm.primaryClip?.getItemAt(0)?.coerceToText(ctx)?.toString().orEmpty()
                            if (t.isNotEmpty()) vm.setInput(t)
                        },
                        onClear = vm::clear,
                    )

                    // Target card
                    if (wide || !editing) TargetCard(
                        modifier = card.align(Alignment.BottomEnd),
                        lang = ui.target,
                        text = ui.output,
                        isTranslating = ui.isTranslating,
                        loadingModel = ui.loadingModel,
                        onCopy = {
                            val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                            cm.setPrimaryClip(ClipData.newPlainText("translation", ui.output))
                        },
                        onShare = { ShareCard.share(ctx, ui.input.trim(), ui.output.trim()) },
                    )

                    // Floating circular Swap button at the seam between cards.
                    if (wide || !editing) Box(
                        modifier = Modifier
                            .align(if (wide) Alignment.TopCenter else Alignment.Center)
                            .padding(end = if (wide) 112.dp else 0.dp, top = if (wide) 4.dp else 0.dp)
                            .size(52.dp)
                            .clip(CircleShape)
                            .background(MaterialTheme.colorScheme.surface)
                            .padding(2.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        IconButton(
                            onClick = vm::swapLang,
                            modifier = Modifier
                                .size(48.dp)
                                .clip(CircleShape)
                                .background(
                                    Brush.linearGradient(
                                        colors = listOf(
                                            MaterialTheme.colorScheme.primary,
                                            MaterialTheme.colorScheme.tertiary,
                                        ),
                                    ),
                                ),
                        ) {
                            Icon(
                                if (wide) Icons.Rounded.SwapHoriz else Icons.Rounded.SwapVert,
                                contentDescription = stringResource(R.string.translate_swap),
                                tint = Color.White,
                            )
                        }
                    }
                }
            }

            Spacer(Modifier.height(14.dp))

            // Keep the action directly above the keyboard.
            Button(
                onClick = {
                    keyboard?.hide()
                    if (ui.isModelMissing) onOpenModels() else vm.translate()
                },
                enabled = ui.input.isNotBlank() && !ui.isTranslating,
                modifier = Modifier
                    .align(Alignment.End)
                    .fillMaxWidth(if (wide) 0.47f else 1f)
                    .height(52.dp),
                shape = RoundedCornerShape(26.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.primary,
                ),
            ) {
                if (ui.isTranslating) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(18.dp),
                        strokeWidth = 2.dp,
                        color = MaterialTheme.colorScheme.onPrimary,
                    )
                    Spacer(Modifier.width(10.dp))
                    Text(
                        stringResource(
                            if (ui.loadingModel) R.string.translate_loading_model
                            else R.string.translate_translating
                        ),
                        fontWeight = FontWeight.SemiBold,
                    )
                } else {
                    Text(
                        stringResource(R.string.translate_title),
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }
        }

        SnackbarHost(snackbarHost, modifier = Modifier.align(Alignment.BottomCenter))
    }
}

/** Neutral-surface input card with header + footer action row. */
@Composable
private fun SourceCard(
    modifier: Modifier,
    lang: TranslateLang,
    text: String,
    onTextChange: (String) -> Unit,
    isRecording: Boolean,
    isTranscribing: Boolean,
    onMic: () -> Unit,
    onCamera: () -> Unit,
    onGallery: () -> Unit,
    onPaste: () -> Unit,
    onClear: () -> Unit,
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(20.dp))
            .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.85f))
            .padding(horizontal = 18.dp, vertical = 16.dp),
    ) {
        Column(modifier = Modifier.fillMaxSize()) {
            CardHeader(
                label = stringResource(R.string.voice_label_source),
                lang = lang,
                accentColor = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (isRecording || isTranscribing) {
                Text(
                    text = stringResource(
                        if (isRecording) R.string.translate_recording
                        else R.string.translate_transcribing
                    ),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.padding(top = 6.dp),
                )
            }
            Spacer(Modifier.height(10.dp))
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f),
            ) {
                BasicTextField(
                    value = text,
                    onValueChange = onTextChange,
                    modifier = Modifier.fillMaxSize(),
                    textStyle = MaterialTheme.typography.bodyLarge.copy(
                        fontSize = 18.sp,
                        lineHeight = 26.sp,
                        color = MaterialTheme.colorScheme.onSurface,
                    ),
                    cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                    decorationBox = { inner ->
                        Box {
                            if (text.isEmpty()) {
                                Text(
                                    text = stringResource(R.string.translate_input_hint),
                                    style = MaterialTheme.typography.bodyLarge.copy(
                                        fontSize = 18.sp,
                                    ),
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                            inner()
                        }
                    },
                )
            }
            // Footer actions
            Row(
                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (text.isNotEmpty()) {
                    Text(
                        text = "${text.length}",
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(end = 4.dp),
                    )
                }
                // 拍照翻译 / 相册图翻译（识别图中文字逐行对照译出）。
                IconButton(onClick = onCamera) {
                    Icon(
                        Icons.Rounded.PhotoCamera,
                        contentDescription = stringResource(R.string.translate_camera),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp),
                    )
                }
                IconButton(onClick = onGallery) {
                    Icon(
                        Icons.Rounded.Image,
                        contentDescription = stringResource(R.string.translate_gallery),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp),
                    )
                }
                IconButton(onClick = onMic) {
                    Icon(
                        imageVector = if (isRecording) Icons.Rounded.Stop else Icons.Rounded.Mic,
                        contentDescription = stringResource(R.string.translate_voice),
                        tint = if (isRecording) MaterialTheme.colorScheme.primary
                               else MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp),
                    )
                }
                IconButton(onClick = onPaste) {
                    Icon(
                        Icons.Rounded.ContentPaste,
                        contentDescription = stringResource(R.string.translate_paste),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.size(20.dp),
                    )
                }
                if (text.isNotEmpty()) {
                    IconButton(onClick = onClear) {
                        Icon(
                            Icons.Rounded.Clear,
                            contentDescription = stringResource(R.string.translate_clear),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            }
        }
    }
}

/** Gradient-tinted output card. */
@Composable
private fun TargetCard(
    modifier: Modifier,
    lang: TranslateLang,
    text: String,
    isTranslating: Boolean,
    loadingModel: Boolean,
    onCopy: () -> Unit,
    onShare: () -> Unit,
) {
    Box(
        modifier = modifier
            .clip(RoundedCornerShape(20.dp))
            .background(
                Brush.linearGradient(
                    colors = listOf(
                        MaterialTheme.colorScheme.primary.copy(alpha = 0.12f),
                        MaterialTheme.colorScheme.tertiary.copy(alpha = 0.12f),
                    ),
                ),
            )
            .padding(horizontal = 18.dp, vertical = 16.dp),
    ) {
        Column(modifier = Modifier.fillMaxSize()) {
            CardHeader(
                label = stringResource(R.string.voice_label_target),
                lang = lang,
                accentColor = MaterialTheme.colorScheme.primary,
            )
            Spacer(Modifier.height(10.dp))
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .verticalScroll(rememberScrollState()),
            ) {
                when {
                    text.isEmpty() && isTranslating -> {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(18.dp),
                                strokeWidth = 2.dp,
                                color = MaterialTheme.colorScheme.primary,
                            )
                            Spacer(Modifier.width(10.dp))
                            Text(
                                text = stringResource(
                                    if (loadingModel) R.string.translate_loading_model
                                    else R.string.translate_translating
                                ),
                                style = MaterialTheme.typography.bodyLarge.copy(fontSize = 18.sp),
                                color = MaterialTheme.colorScheme.primary,
                            )
                        }
                    }
                    text.isEmpty() -> {
                        Text(
                            text = stringResource(R.string.translate_output_placeholder),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            style = MaterialTheme.typography.bodyLarge.copy(fontSize = 18.sp),
                        )
                    }
                    else -> {
                        Text(
                            text = text,
                            style = MaterialTheme.typography.bodyLarge.copy(
                                fontSize = 18.sp,
                                fontWeight = FontWeight.Medium,
                                lineHeight = 26.sp,
                            ),
                            color = MaterialTheme.colorScheme.primary,
                        )
                    }
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (text.isNotEmpty()) {
                    // 品牌分享卡片（渐变卡图 → 系统分享面板）。
                    IconButton(onClick = onShare) {
                        Icon(
                            Icons.Rounded.Share,
                            contentDescription = stringResource(R.string.translate_share),
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                    IconButton(onClick = onCopy) {
                        Icon(
                            Icons.Rounded.ContentCopy,
                            contentDescription = stringResource(R.string.translate_copy),
                            tint = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.size(20.dp),
                        )
                    }
                }
            }
        }
    }
}

/** Color-bar + label + language pill, shared header style for both cards. */
@Composable
private fun CardHeader(
    label: String,
    lang: TranslateLang,
    accentColor: Color,
) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            modifier = Modifier
                .size(width = 4.dp, height = 12.dp)
                .clip(CircleShape)
                .background(accentColor),
        )
        Spacer(Modifier.width(8.dp))
        Text(
            text = label,
            style = MaterialTheme.typography.labelMedium.copy(
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 0.4.sp,
            ),
            color = accentColor,
        )
        Spacer(Modifier.width(10.dp))
        // Language pill
        Box(
            modifier = Modifier
                .clip(RoundedCornerShape(10.dp))
                .background(accentColor.copy(alpha = 0.10f))
                .padding(horizontal = 8.dp, vertical = 2.dp),
        ) {
            Text(
                text = stringResource(if (lang == TranslateLang.ZH) R.string.lang_zh else R.string.lang_en),
                style = MaterialTheme.typography.labelSmall.copy(
                    fontWeight = FontWeight.Medium,
                ),
                color = accentColor,
                textAlign = TextAlign.Center,
            )
        }
    }
}
