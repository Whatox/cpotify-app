package club.legitplayer.cpotify

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage

private val CpBg = Color(0xFF111012)
private val CpCard = Color(0xFF1A191D)
private val CpRim = Color(0x22FFFFFF)
private val CpText = Color(0xFFF5F3F3)
private val CpMuted = Color(0x99FFFFFF)
private val CpAccent = Color(0xFFFF7D45)

class MainActivity : ComponentActivity() {
    private lateinit var store: CpotifyStore

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = CpotifyStore(applicationContext)
        intent?.data?.let { store.handleIncomingUri(it) }
        setContent {
            MaterialTheme(colorScheme = darkColorScheme(background = CpBg, surface = CpCard, primary = CpAccent)) {
                CpotifyRoot(store)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.data?.let { store.handleIncomingUri(it) }
    }
}

@Composable
private fun CpotifyRoot(store: CpotifyStore) {
    var tab by remember { mutableIntStateOf(0) }
    var showSettings by remember { mutableStateOf(false) }
    var showNowPlaying by remember { mutableStateOf(false) }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(listOf(Color(0xFF1C1616), CpBg)))
    ) {
        if (!store.isAuthenticated) {
            LoginScreen(store)
        } else {
            Scaffold(
                containerColor = Color.Transparent,
                bottomBar = {
                    Column {
                        store.currentTrack?.let { tr ->
                            MiniPlayer(tr, store.isPlaying, { store.togglePlayPause() }, { showNowPlaying = true })
                        }
                        NavigationBar(containerColor = Color(0xEE141317)) {
                            val items = listOf(
                                Triple(0, "Главная", Icons.Default.Home),
                                Triple(1, "Поиск", Icons.Default.Search),
                                Triple(2, "Друзья", Icons.Default.People),
                                Triple(3, "Jam", Icons.Default.Podcasts),
                                Triple(4, "Медиатека", Icons.Default.LibraryMusic),
                            )
                            items.forEach { (idx, label, icon) ->
                                NavigationBarItem(
                                    selected = tab == idx,
                                    onClick = { tab = idx },
                                    icon = { Icon(icon, contentDescription = label) },
                                    label = { Text(label, fontSize = 11.sp) },
                                    colors = NavigationBarItemDefaults.colors(
                                        selectedIconColor = CpAccent,
                                        selectedTextColor = CpAccent,
                                        unselectedIconColor = CpMuted,
                                        unselectedTextColor = CpMuted,
                                        indicatorColor = CpAccent.copy(alpha = 0.16f)
                                    )
                                )
                            }
                        }
                    }
                }
            ) { inner ->
                Box(modifier = Modifier.fillMaxSize().padding(inner)) {
                    when (tab) {
                        0 -> HomeTab(store) { showSettings = true }
                        1 -> SearchTab(store)
                        2 -> FriendsTab(store)
                        3 -> JamTab(store)
                        else -> LibraryTab(store)
                    }
                }
            }
        }

        if (showSettings) {
            SettingsDialog(store) { showSettings = false }
        }
        if (showNowPlaying && store.currentTrack != null) {
            NowPlayingDialog(store) { showNowPlaying = false }
        }
        store.miniProfileFriend?.let { friend ->
            MiniProfileDialog(friend) { store.miniProfileFriend = null }
        }
        store.shareTrackTarget?.let { tr ->
            ShareTrackDialog(store, tr) { store.shareTrackTarget = null }
        }
    }
}

@Composable
private fun LoginScreen(store: CpotifyStore) {
    var name by remember { mutableStateOf("") }
    Column(
        modifier = Modifier.fillMaxSize().padding(28.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Text("Cpotify", fontSize = 34.sp, fontWeight = FontWeight.Bold, color = CpText)
        Spacer(Modifier.height(8.dp))
        Text("Музыка, Jam, друзья и синхронный текст на Android", color = CpMuted, fontSize = 14.sp)
        Spacer(Modifier.height(24.dp))
        OutlinedTextField(
            value = name,
            onValueChange = { name = it },
            label = { Text("Ваш ник") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Spacer(Modifier.height(16.dp))
        Button(
            onClick = { store.signIn(name) },
            colors = ButtonDefaults.buttonColors(containerColor = CpAccent, contentColor = Color.Black),
            shape = CircleShape,
            modifier = Modifier.fillMaxWidth().height(50.dp)
        ) {
            Text("Войти в Cpotify", fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
private fun HomeTab(store: CpotifyStore, onOpenSettings: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.weight(1f)) {
                Text(store.username, fontSize = 22.sp, fontWeight = FontWeight.Bold, color = CpText)
                Text("Cpotify Android v1.1.1", fontSize = 12.sp, color = CpMuted)
            }
            IconButton(onClick = onOpenSettings) {
                Icon(Icons.Default.Settings, contentDescription = "Настройки", tint = CpText)
            }
        }
        Spacer(Modifier.height(16.dp))
        Text("Рекомендации", fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = CpText)
        Spacer(Modifier.height(8.dp))
        LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(store.searchTracks) { tr -> TrackCardRow(store, tr) }
        }
    }
}

@Composable
private fun SearchTab(store: CpotifyStore) {
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("Поиск", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = CpText)
        Spacer(Modifier.height(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = store.searchQuery,
                onValueChange = { store.searchQuery = it },
                placeholder = { Text("Трек или исполнитель…") },
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
            Button(onClick = { store.performSearch() }, shape = RoundedCornerShape(12.dp)) {
                Text("Найти")
            }
        }
        Spacer(Modifier.height(12.dp))
        if (store.searchLoading) {
            CircularProgressIndicator(color = CpAccent)
        } else {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(store.searchTracks) { tr -> TrackCardRow(store, tr) }
            }
        }
    }
}

@Composable
private fun FriendsTab(store: CpotifyStore) {
    var subTab by remember { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text("Друзья", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = CpText, modifier = Modifier.weight(1f))
            Row(
                Modifier.clip(CircleShape).background(CpCard).border(1.dp, CpRim, CircleShape).padding(3.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                listOf("Друзья", "Топ").forEachIndexed { i, title ->
                    Box(
                        Modifier
                            .clip(CircleShape)
                            .background(if (subTab == i) Color.White else Color.Transparent)
                            .clickable { subTab = i }
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    ) {
                        Text(title, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = if (subTab == i) Color.Black else CpMuted)
                    }
                }
            }
        }
        Spacer(Modifier.height(12.dp))

        if (subTab == 1) {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(store.friends.sortedByDescending { it.minutes }) { f ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(CpCard).border(1.dp, CpRim, RoundedCornerShape(14.dp)).padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        AsyncImage(model = f.avatarUrl, contentDescription = null, modifier = Modifier.size(38.dp).clip(CircleShape), contentScale = ContentScale.Crop)
                        Spacer(Modifier.width(10.dp))
                        Text(f.username, color = CpText, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                        Text("${f.minutes / 60}ч ${f.minutes % 60}м", color = CpMuted, fontSize = 13.sp)
                    }
                }
            }
        } else if (store.selectedFriend != null) {
            val peer = store.selectedFriend!!
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                IconButton(onClick = { store.selectedFriend = null }) {
                    Icon(Icons.Default.ArrowBack, contentDescription = "Назад", tint = CpText)
                }
                Text(peer.username, fontWeight = FontWeight.Bold, color = CpText, modifier = Modifier.weight(1f).clickable { store.miniProfileFriend = peer })
                TextButton(onClick = { store.miniProfileFriend = peer }) { Text("Профиль") }
            }
            LazyColumn(
                modifier = Modifier.weight(1f).fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                items(store.chatMessages) { msg ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = if (msg.own) Arrangement.End else Arrangement.Start) {
                        if (msg.sharedTrack != null) {
                            Row(
                                Modifier.clip(RoundedCornerShape(14.dp)).background(CpCard).border(1.dp, CpAccent.copy(0.4f), RoundedCornerShape(14.dp))
                                    .clickable { store.playTrack(msg.sharedTrack) }.padding(10.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                AsyncImage(model = msg.sharedTrack.art, contentDescription = null, modifier = Modifier.size(40.dp).clip(RoundedCornerShape(8.dp)))
                                Spacer(Modifier.width(10.dp))
                                Column {
                                    Text(msg.sharedTrack.title, color = CpText, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                                    Text(msg.sharedTrack.artist, color = CpMuted, fontSize = 11.sp)
                                }
                            }
                        } else if (msg.imageUrl != null) {
                            AsyncImage(model = msg.imageUrl, contentDescription = null, modifier = Modifier.sizeIn(maxWidth = 220.dp, maxHeight = 200.dp).clip(RoundedCornerShape(12.dp)))
                        } else {
                            Box(
                                Modifier.clip(RoundedCornerShape(14.dp)).background(if (msg.own) Color.White else CpCard).padding(horizontal = 12.dp, vertical = 8.dp)
                            ) {
                                Text(msg.text, color = if (msg.own) Color.Black else CpText, fontSize = 14.sp)
                            }
                        }
                    }
                }
            }
            Row(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(
                    value = store.chatDraft,
                    onValueChange = { store.chatDraft = it },
                    placeholder = { Text("Сообщение…") },
                    singleLine = true,
                    modifier = Modifier.weight(1f)
                )
                Button(onClick = {
                    val t = store.chatDraft
                    store.chatDraft = ""
                    store.sendChatText(peer.id, t)
                }) { Text("Отпр.") }
            }
        } else {
            val visible = store.friends.filter { it.id !in store.blockedIds }.sortedByDescending { it.id in store.pinnedIds }
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(visible) { f ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(CpCard).border(1.dp, CpRim, RoundedCornerShape(14.dp))
                            .clickable { store.openChat(f) }.padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        AsyncImage(model = f.avatarUrl, contentDescription = null, modifier = Modifier.size(40.dp).clip(CircleShape), contentScale = ContentScale.Crop)
                        Spacer(Modifier.width(10.dp))
                        Column(Modifier.weight(1f)) {
                            Text((if (f.id in store.pinnedIds) "★ " else "") + f.username, color = CpText, fontWeight = FontWeight.SemiBold)
                            Text("В Cpotify", color = CpMuted, fontSize = 12.sp)
                        }
                        IconButton(onClick = { store.togglePin(f.id) }) {
                            Icon(Icons.Default.Star, contentDescription = "Закрепить", tint = if (f.id in store.pinnedIds) CpAccent else CpMuted)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun JamTab(store: CpotifyStore) {
    Column(Modifier.fillMaxSize().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Jam", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = CpText)
        Text(store.jamStatus, color = CpMuted, fontSize = 14.sp)
        if (store.jamCode.isNotEmpty()) {
            Text("Код комнаты: ${store.jamCode}", fontSize = 24.sp, fontWeight = FontWeight.Bold, color = CpAccent)
        }
        Button(onClick = { store.createJam() }, shape = CircleShape, modifier = Modifier.fillMaxWidth()) {
            Text("Создать комнату Jam")
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = store.jamJoinInput,
                onValueChange = { store.jamJoinInput = it.uppercase().take(6) },
                placeholder = { Text("Код (6 символов)") },
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
            Button(onClick = { store.joinJam(store.jamJoinInput) }) { Text("Войти") }
        }
    }
}

@Composable
private fun LibraryTab(store: CpotifyStore) {
    Column(Modifier.fillMaxSize().padding(16.dp)) {
        Text("Медиатека", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = CpText)
        Spacer(Modifier.height(10.dp))
        if (store.likedTracks.isEmpty()) {
            Text("Лайкнутые треки появятся здесь.", color = CpMuted)
        } else {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(store.likedTracks) { tr -> TrackCardRow(store, tr) }
            }
        }
    }
}

@Composable
private fun TrackCardRow(store: CpotifyStore, tr: TrackItem) {
    val ctx = LocalContext.current
    var menuOpen by remember { mutableStateOf(false) }
    val liked = store.likedTracks.any { it.id == tr.id }
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(CpCard)
            .border(1.dp, CpRim, RoundedCornerShape(14.dp))
            .clickable { store.playTrack(tr) }
            .padding(10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        AsyncImage(model = tr.art, contentDescription = null, modifier = Modifier.size(46.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(tr.title, color = CpText, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(tr.artist, color = CpMuted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        IconButton(onClick = { store.toggleLike(tr) }) {
            Icon(if (liked) Icons.Default.Favorite else Icons.Default.FavoriteBorder, contentDescription = null, tint = if (liked) Color(0xFFF43F5E) else CpMuted)
        }
        Box {
            IconButton(onClick = { menuOpen = true }) {
                Icon(Icons.Default.MoreVert, contentDescription = null, tint = CpMuted)
            }
            DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
                DropdownMenuItem(text = { Text("Отправить другу") }, onClick = {
                    menuOpen = false
                    store.shareTrackTarget = tr
                })
                DropdownMenuItem(text = { Text("Копировать ссылку") }, onClick = {
                    menuOpen = false
                    val cb = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    cb.setPrimaryClip(ClipData.newPlainText("Cpotify", store.shareUrl(tr)))
                    Toast.makeText(ctx, "Ссылка Cpotify скопирована", Toast.LENGTH_SHORT).show()
                })
            }
        }
    }
}

@Composable
private fun MiniPlayer(tr: TrackItem, isPlaying: Boolean, onToggle: () -> Unit, onOpen: () -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(Color(0xF0201E24))
            .border(1.dp, CpRim, RoundedCornerShape(16.dp))
            .clickable { onOpen() }
            .padding(10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        AsyncImage(model = tr.art, contentDescription = null, modifier = Modifier.size(40.dp).clip(RoundedCornerShape(9.dp)))
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Text(tr.title, color = CpText, fontWeight = FontWeight.Bold, fontSize = 13.sp, maxLines = 1)
            Text(tr.artist, color = CpMuted, fontSize = 11.sp, maxLines = 1)
        }
        IconButton(onClick = onToggle) {
            Icon(if (isPlaying) Icons.Default.Pause else Icons.Default.PlayArrow, contentDescription = null, tint = CpText)
        }
    }
}

@Composable
private fun NowPlayingDialog(store: CpotifyStore, onDismiss: () -> Unit) {
    val tr = store.currentTrack ?: return
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = CpCard,
        title = { Text(tr.title, color = CpText, maxLines = 1) },
        text = {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                AsyncImage(model = tr.art, contentDescription = null, modifier = Modifier.size(200.dp).clip(RoundedCornerShape(16.dp)), contentScale = ContentScale.Crop)
                Text(tr.artist, color = CpMuted)
                if (store.syncedLyrics.isNotEmpty()) {
                    val sec = store.positionMs / 1000.0
                    val cur = store.syncedLyrics.lastOrNull { it.timeSec <= sec + 0.15 } ?: store.syncedLyrics.first()
                    Text(cur.text, color = CpText, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                }
                Button(onClick = { store.togglePlayPause() }, shape = CircleShape) {
                    Text(if (store.isPlaying) "Пауза" else "Играть")
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Закрыть") } }
    )
}

@Composable
private fun SettingsDialog(store: CpotifyStore, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = CpCard,
        title = { Text("Настройки Cpotify", color = CpText) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text("Режим призрака", color = CpText, modifier = Modifier.weight(1f))
                    Switch(checked = store.ghostMode, onCheckedChange = { store.toggleGhostMode(it) })
                }
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                    Text("Приватный профиль", color = CpText, modifier = Modifier.weight(1f))
                    Switch(checked = store.privateProfile, onCheckedChange = { store.togglePrivateProfile(it) })
                }
                HorizontalDivider(color = CpRim)
                Text("Discord Rich Presence", color = CpText, fontWeight = FontWeight.Bold)
                if (store.discordConnected) {
                    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                        Text("Показывать статус", color = CpText, modifier = Modifier.weight(1f))
                        Switch(checked = store.discordRpcEnabled, onCheckedChange = { store.setDiscordRpc(it) })
                    }
                    Text("Статус в списке Discord", color = CpMuted, fontSize = 12.sp)
                    Row(
                        Modifier.fillMaxWidth().clip(CircleShape).background(CpBg).border(1.dp, CpRim, CircleShape).padding(3.dp),
                        horizontalArrangement = Arrangement.spacedBy(3.dp)
                    ) {
                        listOf("Cpotify", "Исполнитель", "Название трека").forEachIndexed { i, label ->
                            Box(
                                Modifier
                                    .weight(1f)
                                    .clip(CircleShape)
                                    .background(if (store.discordStatusDisplay == i) Color.White else Color.Transparent)
                                    .clickable { store.setDiscordDisplayMode(i) }
                                    .padding(vertical = 7.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(label, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, color = if (store.discordStatusDisplay == i) Color.Black else CpMuted)
                            }
                        }
                    }
                } else {
                    Button(onClick = { store.startDiscordAuth() }, shape = CircleShape) {
                        Text("Подключить Discord")
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Готово") } },
        dismissButton = { TextButton(onClick = { store.signOut(); onDismiss() }) { Text("Выйти", color = Color(0xFFF87171)) } }
    )
}

@Composable
private fun MiniProfileDialog(friend: FriendItem, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = CpCard,
        title = { Text(friend.username, color = CpText) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                AsyncImage(model = friend.avatarUrl, contentDescription = null, modifier = Modifier.size(64.dp).clip(CircleShape))
                Text("Пользователь Cpotify", color = CpAccent, fontSize = 13.sp)
                Text("Прослушиваний: ${friend.plays} · ${friend.minutes / 60}ч ${friend.minutes % 60}м", color = CpMuted, fontSize = 12.sp)
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Закрыть") } }
    )
}

@Composable
private fun ShareTrackDialog(store: CpotifyStore, tr: TrackItem, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = CpCard,
        title = { Text("Отправить «${tr.title}»", color = CpText, maxLines = 1) },
        text = {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.heightIn(max = 260.dp)) {
                items(store.friends) { f ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(CpBg)
                            .clickable { store.sendTrackToFriend(f, tr); onDismiss() }.padding(10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(f.username, color = CpText, modifier = Modifier.weight(1f))
                        Text("Отправить", color = CpAccent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("Отмена") } }
    )
}
