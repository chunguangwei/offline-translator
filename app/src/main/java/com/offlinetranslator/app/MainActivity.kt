package com.offlinetranslator.app

import android.os.Bundle
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.absolutePadding
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.unit.dp
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.hilt.navigation.compose.hiltViewModel
import com.offlinetranslator.app.core.designsystem.theme.OfflineTranslatorTheme
import com.offlinetranslator.app.feature.shell.AppShell
import com.offlinetranslator.app.feature.shell.AppShellViewModel
import com.offlinetranslator.app.feature.splash.SplashScreen
import dagger.hilt.android.AndroidEntryPoint

/**
 * Single Activity host. Compose Navigation drives all screens.
 *
 * Inherits [AppCompatActivity] (instead of `ComponentActivity`) so that
 * `AppCompatDelegate.setApplicationLocales()` reliably propagates the per-app
 * language preference on **all API levels we support (26+)**:
 *
 *  - On API 33+, the framework's `LocaleManager` natively handles the change,
 *    but AppCompat is still the canonical entry point that ties our settings
 *    UI to the system per-app language picker.
 *  - On API 32 and below, AppCompat is the *only* path that works — without
 *    it, calling `setApplicationLocales` is silently ignored.
 *
 * We removed `locale` and `layoutDirection` from `<activity android:configChanges>`
 * in the manifest so Android recreates the Activity on locale change, which
 * is what makes the in-memory Compose tree pick up the new resource bundle.
 */
@AndroidEntryPoint
class MainActivity : AppCompatActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(0, 0),
            navigationBarStyle = SystemBarStyle.auto(0, 0),
        )
        super.onCreate(savedInstanceState)
        val layouts = WindowInfoTracker.getOrCreate(this).windowLayoutInfo(this)
        setContent {
            val vm: AppShellViewModel = hiltViewModel()
            val themeMode by vm.themeMode.collectAsState()
            OfflineTranslatorTheme(themeMode = themeMode) {
                // 冷启动先放品牌启动页（眨眼 logo / 远程运营图），结束后淡入主界面。
                // rememberSaveable：旋转或系统重建不重放启动页。
                var splashDone by rememberSaveable { mutableStateOf(false) }
                Crossfade(targetState = splashDone, animationSpec = tween(450), label = "splash") { done ->
                    if (done) {
                        val layout by layouts.collectAsStateWithLifecycle(initialValue = null)
                        val seams = layout?.displayFeatures.orEmpty().filterIsInstance<FoldingFeature>()
                            .filter { it.isSeparating || it.occlusionType == FoldingFeature.OcclusionType.FULL }
                        // Keep one NavHost alive through posture changes. A physical gap
                        // must never cut through a text field or the navigation bar.
                        BoxWithConstraints(Modifier.fillMaxSize()) {
                            val columns = seams.filter { it.orientation == FoldingFeature.Orientation.VERTICAL }
                            val horizontal = safeSpan(constraints.maxWidth, columns.map {
                                it.bounds.left..it.bounds.right
                            })
                            val book = maxWidth >= 720.dp && seams.size == 1 && columns.singleOrNull()?.let {
                                it.bounds.width() == 0 && kotlin.math.abs(it.bounds.left - constraints.maxWidth / 2) <= 1
                            } == true
                            val vertical = safeSpan(constraints.maxHeight, seams.filter {
                                it.orientation == FoldingFeature.Orientation.HORIZONTAL
                            }.map { it.bounds.top..it.bounds.bottom })
                            val density = LocalDensity.current
                            val bottom = with(density) { (constraints.maxHeight - vertical.last).toDp() }
                            AppShell(Modifier.absolutePadding(
                                left = with(density) { horizontal.first.toDp() },
                                right = with(density) { (constraints.maxWidth - horizontal.last).toDp() },
                                top = with(density) { vertical.first.toDp() },
                                bottom = bottom,
                            ).consumeWindowInsets(PaddingValues(bottom = bottom)), book = book)
                        }
                    } else SplashScreen(onFinished = { splashDone = true })
                }
            }
        }
    }
}

// Endpoints represent physical pixel boundaries, including zero-width creases.
internal fun safeSpan(size: Int, gaps: List<IntRange>): IntRange {
    var start = 0
    var best = 0..0
    for (gap in gaps.sortedBy { it.first }) {
        if (gap.first <= 0 || gap.last >= size) continue
        if (gap.first - start > best.last - best.first) best = start..gap.first
        start = maxOf(start, gap.last)
    }
    return if (size - start > best.last - best.first) start..size else best
}
