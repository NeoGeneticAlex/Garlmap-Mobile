package nl.neogenetic.garlmap

import android.Manifest
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture

val Cyan = Color(0xFF54EDED)
val Lime = Color(0xFFAAFF00)
private val colors = darkColorScheme(
    primary = Cyan, onPrimary = Color.Black, secondary = Lime, onSecondary = Color.Black,
    secondaryContainer = Color(0xFF2E3A10), onSecondaryContainer = Lime,
    background = Color.Black, surface = Color.Black, onSurface = Color.White,
    surfaceContainer = Color(0xFF1A1A1D), surfaceContainerHigh = Color(0xFF242428),
    surfaceContainerHighest = Color(0xFF2C2C31), onSurfaceVariant = Color(0xFFB4B4BC),
)

class MainActivity : ComponentActivity() {
    private var controller: ListenableFuture<MediaController>? = null
    private val model get() = (application as GarlmapApp).model

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bars = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(bars, bars)
        if (savedInstanceState == null) handle(intent)
        setContent { MaterialTheme(colors) { Root(model) } }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent) {
        if (intent.action == Intent.ACTION_VIEW) intent.data?.let(model::open)
    }

    override fun onStart() {
        super.onStart()
        // This starts the service, which shows the controls outside of the app
        controller = MediaController.Builder(
            this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync()
    }

    override fun onStop() {
        controller?.let(MediaController::releaseFuture)
        controller = null
        super.onStop()
    }
}

private val audioPermission =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Manifest.permission.READ_MEDIA_AUDIO
    else Manifest.permission.READ_EXTERNAL_STORAGE

@Composable
fun Root(model: Model) {
    val context = LocalContext.current
    fun allowed() = context.checkSelfPermission(audioPermission) == PackageManager.PERMISSION_GRANTED
    var hasAccess by remember { mutableStateOf(allowed()) }
    var asked by rememberSaveable { mutableStateOf(false) }
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) {
        hasAccess = allowed()
        asked = true
    }
    val ask = {
        launcher.launch(
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                arrayOf(audioPermission, Manifest.permission.POST_NOTIFICATIONS)
            else arrayOf(audioPermission))
    }
    LifecycleResumeEffect(Unit) {
        hasAccess = allowed()
        onPauseOrDispose {}
    }
    LaunchedEffect(hasAccess) { if (hasAccess) model.start() else if (!asked) ask() }

    var tab by rememberSaveable { mutableIntStateOf(0) }
    val tabs = listOf(
        "Speler" to R.drawable.ic_play, "Lijst" to R.drawable.ic_list,
        "Zoeken" to R.drawable.ic_search, "Instellingen" to R.drawable.ic_settings)
    Scaffold(bottomBar = {
        NavigationBar {
            tabs.forEachIndexed { index, (name, icon) ->
                NavigationBarItem(
                    selected = tab == index, onClick = { tab = index },
                    icon = { Icon(painterResource(icon), null) }, label = { Text(name) })
            }
        }
    }) { space ->
        val modifier = Modifier.fillMaxSize().padding(space).consumeWindowInsets(space)
        if (!hasAccess) {
            NoAccess(modifier) {
                if (asked) {
                    context.startActivity(Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", context.packageName, null)))
                } else ask()
            }
        } else when (tab) {
            0 -> PlayerScreen(model, modifier)
            1 -> QueueScreen(model, modifier)
            2 -> SearchScreen(model, modifier)
            else -> SettingsScreen(model, modifier)
        }
    }
    model.message?.let { text ->
        AlertDialog(
            onDismissRequest = { model.message = null }, text = { Text(text) },
            confirmButton = { TextButton({ model.message = null }) { Text("OK") } })
    }
}

@Composable
private fun NoAccess(modifier: Modifier, onClick: () -> Unit) {
    Column(modifier.padding(32.dp), Arrangement.Center, Alignment.CenterHorizontally) {
        Text("Geen toegang tot je muziek", style = MaterialTheme.typography.titleLarge)
        Text(
            "Garlmap heeft toegang tot muziek en audio nodig om je nummers te vinden.",
            Modifier.padding(vertical = 16.dp), textAlign = TextAlign.Center)
        Button(onClick) { Text("Toegang geven") }
    }
}
