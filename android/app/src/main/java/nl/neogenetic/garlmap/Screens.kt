package nl.neogenetic.garlmap

import android.graphics.Bitmap
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import kotlinx.coroutines.delay

/** The engine is not a Compose state, so read the version to follow it. */
@Composable
private fun engineOf(model: Model): Engine {
    model.version
    return model.engine
}

@Composable
private fun IconAction(
    @DrawableRes icon: Int, name: String, modifier: Modifier = Modifier,
    tint: Color = Cyan, enabled: Boolean = true, onClick: () -> Unit,
) {
    IconButton(onClick, modifier.size(52.dp), enabled) {
        Icon(painterResource(icon), name, Modifier.size(28.dp), if (enabled) tint else Color.Gray)
    }
}

@Composable
fun Cover(model: Model, song: Song?, size: Dp) {
    val pixels = if (size > 100.dp) 640 else 128
    val image by produceState<Bitmap?>(null, song?.albumId, pixels) {
        value = song?.let { model.cover(it, pixels) }
    }
    if (song == null) {
        Image(painterResource(R.drawable.garlmap_logo), null, Modifier.size(size))
        return
    }
    Box(
        Modifier.size(size).clip(RoundedCornerShape(if (size > 100.dp) 14.dp else 5.dp))
            .background(Color(0xFF2C2C31)), Alignment.Center,
    ) {
        val bitmap = image
        if (bitmap != null) {
            Image(bitmap.asImageBitmap(), null, Modifier.size(size), contentScale = ContentScale.Crop)
        } else {
            Icon(painterResource(R.drawable.ic_note), null, Modifier.size(size * 0.45f), Color.Gray)
        }
    }
}

@Composable
private fun SongRow(
    model: Model, song: Song, modifier: Modifier = Modifier, end: @Composable () -> Unit = {},
) {
    Row(
        modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Cover(model, song, 46.dp)
        Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
            Text(song.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                listOf(song.artist, song.album).filter { it.isNotEmpty() }.joinToString(" · "),
                color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
                overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium)
        }
        Text(clock(song.duration), color = MaterialTheme.colorScheme.onSurfaceVariant,
            style = MaterialTheme.typography.bodySmall)
        end()
        Spacer(Modifier.width(8.dp))
    }
}

@Composable
fun PlayerScreen(model: Model, modifier: Modifier) {
    val engine = engineOf(model)
    val song = engine.current
    var showsLyrics by rememberSaveable { mutableStateOf(false) }
    Column(modifier.padding(24.dp, 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) {
            if (showsLyrics) LyricsPane(model) else Cover(model, song, min(min(maxWidth, maxHeight), 360.dp))
        }
        Text(
            song?.title ?: "Welkom bij Garlmap", Modifier.padding(top = 18.dp), color = Lime,
            style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold,
            maxLines = 2, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
        Text(
            song?.artist ?: if (model.isLoading) "Je muziek wordt gelezen…" else "Start een nieuwe mix",
            color = Cyan, style = MaterialTheme.typography.titleMedium,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(
            listOfNotNull(song?.album, song?.date?.take(4)).filter { it.isNotEmpty() }.joinToString(" · "),
            color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
        Progress(model, song)
        Row(horizontalArrangement = Arrangement.spacedBy(24.dp), verticalAlignment = Alignment.CenterVertically) {
            IconAction(R.drawable.ic_previous, "Vorige") { engine.previous() }
            FilledIconButton({ engine.togglePlay() }, Modifier.size(72.dp)) {
                Icon(
                    painterResource(if (model.isPlaying) R.drawable.ic_pause else R.drawable.ic_play),
                    if (model.isPlaying) "Pauze" else "Afspelen", Modifier.size(40.dp))
            }
            IconAction(R.drawable.ic_next, "Volgende") { engine.next() }
        }
        Row(
            Modifier.fillMaxWidth().padding(top = 16.dp), Arrangement.SpaceBetween,
            Alignment.CenterVertically,
        ) {
            IconAction(
                R.drawable.ic_lyrics, if (showsLyrics) "Verberg songtekst" else "Toon songtekst",
                tint = if (showsLyrics) Lime else Cyan) { showsLyrics = !showsLyrics }
            Button(
                { engine.newMix() }, enabled = !model.isLoading,
                colors = ButtonDefaults.buttonColors(containerColor = Lime, contentColor = Color.Black),
            ) {
                Icon(painterResource(R.drawable.ic_shuffle), null)
                Text("Nieuwe mix", Modifier.padding(start = 8.dp), fontWeight = FontWeight.Bold)
            }
            IconAction(
                R.drawable.ic_stop, if (engine.stopsAfterCurrent) "Toch doorspelen" else "Stop na dit nummer",
                tint = if (engine.stopsAfterCurrent) Lime else Cyan, enabled = song != null,
            ) { engine.toggleStopAfterCurrent() }
        }
    }
}

@Composable
private fun Progress(model: Model, song: Song?) {
    val duration = song?.duration ?: 0.0
    var time by remember { mutableDoubleStateOf(0.0) }
    var dragged by remember { mutableStateOf<Float?>(null) }
    LaunchedEffect(model.version) {
        while (true) {
            time = if (song == null) 0.0 else model.music.time
            delay(400)
        }
    }
    val shown = (dragged?.toDouble() ?: time).coerceIn(0.0, duration)
    Slider(
        shown.toFloat(), { dragged = it }, Modifier.padding(top = 8.dp), song != null,
        valueRange = 0f..maxOf(duration, 1.0).toFloat(),
        onValueChangeFinished = {
            dragged?.let {
                model.music.seek(it.toDouble())
                time = it.toDouble()
            }
            dragged = null
        })
    Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
        Text(clock(shown), style = MaterialTheme.typography.bodySmall)
        Text(clock(duration), style = MaterialTheme.typography.bodySmall)
    }
}

@Composable
private fun LyricsPane(model: Model) {
    LaunchedEffect(model.engine.current?.id, model.lyrics) { model.loadLyrics() }
    when (val state = model.lyrics) {
        Model.LyricsState.None -> Unit
        Model.LyricsState.Searching -> CircularProgressIndicator()
        is Model.LyricsState.Missing -> Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(state.reason, textAlign = TextAlign.Center)
            TextButton({ model.loadLyrics(refresh = true) }) { Text("Opnieuw zoeken") }
        }
        is Model.LyricsState.Found -> {
            val list = rememberLazyListState()
            val current by produceState(-1, state) {
                while (true) {
                    val time = model.music.time + 0.3
                    value = state.lines.indexOfLast { it.time != null && it.time <= time }
                    delay(250)
                }
            }
            LaunchedEffect(current) {
                if (current >= 0) list.animateScrollToItem(maxOf(0, current - 3))
            }
            LazyColumn(Modifier.fillMaxWidth(), list, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                itemsIndexed(state.lines) { index, line ->
                    Text(
                        line.text, color = if (index == current) Lime else Color(0xFFD8D8DC),
                        fontWeight = if (index == current) FontWeight.Bold else null,
                        style = MaterialTheme.typography.titleMedium)
                }
            }
        }
    }
}

@Composable
fun QueueScreen(model: Model, modifier: Modifier) {
    var showsHistory by rememberSaveable { mutableStateOf(false) }
    Column(modifier) {
        TabRow(if (showsHistory) 1 else 0) {
            Tab(!showsHistory, { showsHistory = false }, text = { Text("Hierna") })
            Tab(showsHistory, { showsHistory = true }, text = { Text("Eerder gespeeld") })
        }
        if (showsHistory) History(model, Modifier.weight(1f)) else Upcoming(model, Modifier.weight(1f))
    }
}

@Composable
private fun History(model: Model, modifier: Modifier) {
    val engine = engineOf(model)
    val songs = remember(model.version) { engine.history }
    LazyColumn(modifier.fillMaxWidth()) {
        if (songs.isEmpty()) {
            item {
                Text(
                    "Nog niets gespeeld.",
                    Modifier.fillMaxWidth().padding(48.dp), textAlign = TextAlign.Center)
            }
        }
        items(songs) { song ->
            SongRow(model, song, Modifier.clickable {
                engine.add(listOf(song), "title:${song.title}", Engine.Place.NOW)
            })
        }
    }
}

@Composable
private fun Upcoming(model: Model, modifier: Modifier) {
    val engine = engineOf(model)
    val shown = if (engine.stopsAfterCurrent) engine.parked else engine.upcoming
    val blocks = remember(model.version) {
        // Items of one rule are always next to each other, unless something was added in between
        val result = mutableListOf<MutableList<QueueItem>>()
        shown.forEach { item ->
            if (result.lastOrNull()?.first()?.group == item.group) result.last() += item
            else result += mutableListOf(item)
        }
        result.toList()
    }
    LazyColumn(modifier) {
        val song = engine.current
        if (song == null) {
            item {
                Text(
                    "Er speelt nog niets. Start een mix of voeg bij Zoeken een regel toe.",
                    Modifier.fillMaxWidth().padding(48.dp), textAlign = TextAlign.Center)
            }
        } else {
            item {
                Text("Nu", Modifier.padding(16.dp, 12.dp, 16.dp, 4.dp), color = Lime)
                SongRow(model, song, Modifier.background(Lime.copy(alpha = 0.14f)))
            }
        }
        if (engine.stopsAfterCurrent) {
            item {
                Row(Modifier.padding(start = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Garlmap stopt na dit nummer", Modifier.weight(1f))
                    TextButton({ engine.toggleStopAfterCurrent() }) { Text("Toch doorspelen") }
                }
            }
        }
        blocks.forEach { block ->
            val first = block.first()
            item(key = "rule-${first.id}") {
                HorizontalDivider(Modifier.padding(top = 8.dp))
                Row(
                    Modifier.fillMaxWidth().padding(start = 16.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        first.rule, Modifier.weight(1f).padding(vertical = 14.dp), Cyan,
                        fontFamily = FontFamily.Monospace)
                    if (first.isFallback) {
                        Text("terugvalregel", Modifier.padding(end = 12.dp),
                            style = MaterialTheme.typography.bodySmall)
                    } else {
                        TextButton({ engine.remove(block.map { it.id }.toSet()) }) { Text("Verwijder") }
                    }
                }
            }
            items(block.take(200), key = { it.id }) { item ->
                engine.byId[item.song]?.let { next ->
                    SongRow(
                        model, next,
                        if (engine.stopsAfterCurrent) Modifier else Modifier.clickable { engine.jump(item.id) },
                    ) {
                        IconAction(R.drawable.ic_close, "Verwijder ${next.title}", tint = Color.Gray) {
                            engine.remove(setOf(item.id))
                        }
                    }
                }
            }
            if (block.size > 200) {
                item { Text("en nog ${block.size - 200} nummers", Modifier.padding(16.dp)) }
            }
        }
    }
}

private val examples = listOf(
    "artist:queen" to "Alles van één artiest",
    "genre:metal order=shuffle limit=50" to "50 willekeurige metalnummers",
    "date:1980-1989 order=shuffle" to "De jaren 80, geschud",
    "order=albumshuffle" to "Hele albums, in willekeurige volgorde",
    "album:live artist:^(?!.*metallica)" to "Livealbums, behalve van Metallica",
)

@Composable
fun SearchScreen(model: Model, modifier: Modifier) {
    val engine = engineOf(model)
    val focus = LocalFocusManager.current
    var text by rememberSaveable { mutableStateOf("") }
    val rule = text.trim()
    val results by produceState<List<Song>?>(null, rule, engine.songs) {
        value = null
        if (rule.isEmpty()) return@produceState
        delay(250)
        value = model.search(rule)
    }
    Column(modifier.imePadding()) {
        OutlinedTextField(
            text, { text = it }, Modifier.fillMaxWidth().padding(16.dp, 12.dp),
            textStyle = MaterialTheme.typography.bodyLarge.copy(fontFamily = FontFamily.Monospace),
            placeholder = { Text("Zoekregel, bijvoorbeeld artist:queen") },
            trailingIcon = {
                if (text.isNotEmpty()) IconAction(R.drawable.ic_close, "Wis de zoekregel") { text = "" }
            },
            keyboardOptions = KeyboardOptions(
                KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }), singleLine = true)
        if (rule.isEmpty()) {
            Suggestions(model) { text = it }
            return@Column
        }
        val found = results
        Row(Modifier.padding(horizontal = 16.dp), Arrangement.spacedBy(6.dp)) {
            @Composable
            fun action(name: String, onClick: () -> Unit) = OutlinedButton(
                {
                    focus.clearFocus()
                    onClick()
                }, Modifier.weight(1f), !found.isNullOrEmpty(), RoundedCornerShape(10.dp),
                contentPadding = ButtonDefaults.TextButtonContentPadding,
            ) { Text(name, maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelMedium) }
            action("Speel nu") { model.add(rule, Engine.Place.NOW) }
            action("Hierna") { model.add(rule, Engine.Place.NEXT) }
            action("Achteraan") { model.add(rule, Engine.Place.LAST) }
            action("Terugval") { model.setFallback(rule) }
        }
        Text(
            if (found == null) "Zoeken…" else "${found.size} nummers · ${clock(found.sumOf { it.duration })}",
            Modifier.padding(16.dp, 8.dp), style = MaterialTheme.typography.bodySmall)
        LazyColumn {
            items(found.orEmpty().take(500), key = { it.id }) { song ->
                var menu by remember { mutableStateOf(false) }
                fun add(place: Engine.Place) {
                    menu = false
                    engine.add(listOf(song), song.title, place)
                }
                Box {
                    SongRow(model, song, Modifier.clickable { menu = true })
                    DropdownMenu(menu, { menu = false }) {
                        DropdownMenuItem({ Text("Speel nu") }, { add(Engine.Place.NOW) })
                        DropdownMenuItem({ Text("Hierna") }, { add(Engine.Place.NEXT) })
                        DropdownMenuItem({ Text("Achteraan") }, { add(Engine.Place.LAST) })
                    }
                }
            }
        }
    }
}

@Composable
private fun Suggestions(model: Model, choose: (String) -> Unit) {
    LazyColumn {
        if (model.recent.isNotEmpty()) {
            item { Text("Eerder gebruikt", Modifier.padding(16.dp, 8.dp), color = Lime) }
            items(model.recent) { rule ->
                Row(
                    Modifier.fillMaxWidth().clickable { choose(rule) }.padding(start = 16.dp, end = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(rule, Modifier.weight(1f), fontFamily = FontFamily.Monospace)
                    IconAction(R.drawable.ic_close, "Vergeet $rule", tint = Color.Gray) { model.forget(rule) }
                }
            }
        }
        item { Text("Voorbeelden", Modifier.padding(16.dp, 8.dp), color = Lime) }
        items(examples) { (rule, meaning) ->
            Column(Modifier.fillMaxWidth().clickable { choose(rule) }.padding(16.dp, 10.dp)) {
                Text(rule, color = Cyan, fontFamily = FontFamily.Monospace)
                Text(meaning, style = MaterialTheme.typography.bodySmall)
            }
        }
        item {
            Text("Zo werkt het", Modifier.padding(16.dp, 8.dp), color = Lime)
            Text(
                "Zoek op ${Song.fields.joinToString()}. Sorteer met order=disk, alpha, date, shuffle of " +
                    "albumshuffle. Keer om met asc=no en beperk met limit=25. Losse woorden zoeken in " +
                    "alles. Met hoofdletters zoekt hij precies.",
                Modifier.padding(16.dp, 4.dp, 16.dp, 24.dp), style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
fun SettingsScreen(model: Model, modifier: Modifier) {
    val engine = engineOf(model)
    val links = LocalUriHandler.current
    var choosing by rememberSaveable { mutableStateOf(false) }
    if (choosing) {
        LazyColumn(modifier) {
            item { TextButton({ choosing = false }, Modifier.padding(8.dp)) { Text("Terug") } }
            items(listOf("") + model.folders) { folder ->
                ListItem(
                    { Text(if (folder.isEmpty()) "Alle muziek" else folder) },
                    Modifier.clickable {
                        choosing = false
                        model.openFolder(folder)
                    },
                    trailingContent = {
                        if (folder == model.folder) Icon(painterResource(R.drawable.ic_check), "Gekozen", tint = Lime)
                    })
            }
        }
        return
    }
    LazyColumn(modifier) {
        item {
            ListItem(
                { Text("Map") }, Modifier.clickable { choosing = true },
                supportingContent = { Text(model.folder.ifEmpty { "Alle muziek op dit toestel" }) })
            ListItem(
                { Text("Nummers") },
                supportingContent = { Text(if (model.isLoading) "Laden…" else "${engine.songs.size}") },
                trailingContent = { TextButton({ model.reload() }) { Text("Opnieuw lezen") } })
            HorizontalDivider()
            ListItem(
                { Text("Terugvalregel") },
                supportingContent = { Text(engine.fallback, fontFamily = FontFamily.Monospace) },
                trailingContent = {
                    if (engine.fallback != "order=shuffle") {
                        TextButton({ model.setFallback("order=shuffle") }) { Text("Standaard") }
                    }
                })
            Text(
                "Speelt als alle regels op zijn. Je verandert hem bij Zoeken met Terugval.",
                Modifier.padding(16.dp, 0.dp, 16.dp, 12.dp), style = MaterialTheme.typography.bodySmall)
            HorizontalDivider()
            ListItem(
                { Text("Artiesten spreiden") },
                supportingContent = { Text("Dezelfde artiest zit minstens 8 nummers uit elkaar") },
                trailingContent = { Switch(model.spreadArtists, model::changeSpreadArtists) })
            ListItem(
                { Text("Al gespeeld: ${engine.played.size}") },
                supportingContent = { Text("Een nummer komt pas terug als alle andere geweest zijn") },
                trailingContent = {
                    TextButton({ engine.forgetPlayed() }, enabled = engine.played.isNotEmpty()) { Text("Wissen") }
                })
            HorizontalDivider()
            ListItem(
                { Text("Songteksten online zoeken") },
                supportingContent = { Text("Stuurt titel en artiest naar LRCLIB, een gratis tekstendienst") },
                trailingContent = { Switch(model.onlineLyrics, model::changeOnlineLyrics) })
            HorizontalDivider()
            ListItem(
                { Text("Garlmap van Jelmer van Arnhem") },
                Modifier.clickable { links.openUri("https://github.com/Jelmerro/Garlmap") })
            ListItem(
                { Text("Broncode van deze app") },
                Modifier.clickable { links.openUri("https://github.com/NeoGeneticAlex/Garlmap-Mobile") },
                supportingContent = {
                    Text("Vrije software onder de GPL, versie 3 of later. Versie " +
                        "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
                })
            Spacer(Modifier.height(24.dp))
        }
    }
}
