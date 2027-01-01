package club.legitplayer.cpotify

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom

data class TrackItem(
    val id: String,
    val uri: String,
    val title: String,
    val artist: String,
    val album: String,
    val art: String,
    val previewUrl: String = "",
    val durationMs: Long = 0L,
)

data class LyricLine(val timeSec: Double, val text: String)

data class FriendItem(
    val id: String,
    val username: String,
    val avatarUrl: String,
    val plays: Int,
    val minutes: Int,
    val hasCpotify: Boolean = true,
)

data class ChatMessage(
    val id: String,
    val sender: String,
    val own: Boolean,
    val text: String,
    val imageUrl: String? = null,
    val sharedTrack: TrackItem? = null,
)

class CpotifyStore(private val ctx: Context) {
    companion object {
        const val API_BASE = "https://cpotify.legitplayer.club"
        const val WS_URL = "wss://cpotify.legitplayer.club/ws"
        const val DISCORD_APP_ID = "1236284729846665266"
        const val DISCORD_REDIRECT = "discord-1236284729846665266://authorize"
    }

    private val prefs = ctx.getSharedPreferences("cpotify_prefs", Context.MODE_PRIVATE)
    private val http = OkHttpClient()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val player = ExoPlayer.Builder(ctx).build()

    var username by mutableStateOf(prefs.getString("username", "Cpotify User") ?: "Cpotify User")
    var isAuthenticated by mutableStateOf(prefs.getBoolean("authed", false))
    var searchQuery by mutableStateOf("")
    var searchLoading by mutableStateOf(false)
    val searchTracks = mutableStateListOf<TrackItem>()
    val likedTracks = mutableStateListOf<TrackItem>()

    var currentTrack by mutableStateOf<TrackItem?>(null)
    var isPlaying by mutableStateOf(false)
    var positionMs by mutableStateOf(0L)
    var durationMs by mutableStateOf(0L)
    val syncedLyrics = mutableStateListOf<LyricLine>()

    // Friends & Chat
    val friends = mutableStateListOf<FriendItem>()
    var selectedFriend by mutableStateOf<FriendItem?>(null)
    val chatMessages = mutableStateListOf<ChatMessage>()
    var chatDraft by mutableStateOf("")
    var chatStatus by mutableStateOf("")
    var miniProfileFriend by mutableStateOf<FriendItem?>(null)
    var shareTrackTarget by mutableStateOf<TrackItem?>(null)
    var pinnedIds by mutableStateOf(prefs.getStringSet("pinned_friends", emptySet()) ?: emptySet())
    var blockedIds by mutableStateOf(prefs.getStringSet("blocked_friends", emptySet()) ?: emptySet())

    // Jam
    var jamCode by mutableStateOf("")
    var jamJoinInput by mutableStateOf("")
    var jamStatus by mutableStateOf("Не в комнате")
    private var ws: WebSocket? = null

    // Privacy & Discord RPC
    var ghostMode by mutableStateOf(prefs.getBoolean("ghost_mode", false))
    var privateProfile by mutableStateOf(prefs.getBoolean("private_profile", false))
    var discordConnected by mutableStateOf(!prefs.getString("discord_access", "").isNullOrEmpty())
    var discordRpcEnabled by mutableStateOf(prefs.getBoolean("discord_rpc_on", true))
    /// 0 = Cpotify, 1 = Исполнитель, 2 = Название трека
    var discordStatusDisplay by mutableIntStateOf(prefs.getInt("discord_status_display", 0))
    var discordError by mutableStateOf<String?>(null)
    private var discordVerifier = ""

    private var chatPollJob: Job? = null

    init {
        player.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing
                updateDiscordRpc()
            }
        })
        scope.launch {
            while (true) {
                if (isPlaying) {
                    positionMs = player.currentPosition.coerceAtLeast(0L)
                    durationMs = player.duration.coerceAtLeast(currentTrack?.durationMs ?: 0L)
                }
                delay(300)
            }
        }
        if (isAuthenticated) {
            refreshFriends()
            performSearch("Poshlaya Molly")
        }
    }

    fun signIn(name: String) {
        val clean = name.trim().ifEmpty { "Cpotify User" }
        username = clean
        isAuthenticated = true
        prefs.edit().putString("username", clean).putBoolean("authed", true).apply()
        refreshFriends()
        performSearch("Poshlaya Molly")
    }

    fun signOut() {
        isAuthenticated = false
        player.stop()
        prefs.edit().putBoolean("authed", false).apply()
    }

    fun toggleGhostMode(v: Boolean) {
        ghostMode = v
        prefs.edit().putBoolean("ghost_mode", v).apply()
    }

    fun togglePrivateProfile(v: Boolean) {
        privateProfile = v
        prefs.edit().putBoolean("private_profile", v).apply()
    }

    fun setDiscordRpc(v: Boolean) {
        discordRpcEnabled = v
        prefs.edit().putBoolean("discord_rpc_on", v).apply()
        updateDiscordRpc()
    }

    fun setDiscordDisplayMode(mode: Int) {
        discordStatusDisplay = mode.coerceIn(0, 2)
        prefs.edit().putInt("discord_status_display", discordStatusDisplay).apply()
        updateDiscordRpc()
    }

    fun startDiscordAuth() {
        val rnd = ByteArray(32).also { SecureRandom().nextBytes(it) }
        discordVerifier = Base64.encodeToString(rnd, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
        val challenge = Base64.encodeToString(
            MessageDigest.getInstance("SHA-256").digest(discordVerifier.toByteArray()),
            Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING
        )
        val authUrl = "https://discord.com/oauth2/authorize" +
            "?client_id=$DISCORD_APP_ID" +
            "&response_type=code" +
            "&redirect_uri=${URLEncoder.encode(DISCORD_REDIRECT, "UTF-8")}" +
            "&scope=${URLEncoder.encode("openid sdk.social_layer_presence", "UTF-8")}" +
            "&code_challenge=$challenge" +
            "&code_challenge_method=S256"
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(authUrl)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(intent)
    }

    fun handleIncomingUri(uri: Uri) {
        val scheme = uri.scheme?.lowercase() ?: return
        if (scheme == "cpotify") {
            val host = uri.host?.lowercase() ?: ""
            val seg = uri.pathSegments.firstOrNull() ?: ""
            if (host == "jam" && seg.isNotEmpty()) {
                jamJoinInput = seg.uppercase()
                joinJam(seg.uppercase())
            } else if (host == "track" && seg.isNotEmpty()) {
                searchQuery = seg
                performSearch(seg)
            }
            return
        }
        if (scheme == "discord-$DISCORD_APP_ID") {
            val code = uri.getQueryParameter("code") ?: return
            exchangeDiscordCode(code)
        }
    }

    private fun exchangeDiscordCode(code: String) {
        scope.launch(Dispatchers.IO) {
            try {
                val form = "client_id=$DISCORD_APP_ID&grant_type=authorization_code" +
                    "&code=${URLEncoder.encode(code, "UTF-8")}" +
                    "&redirect_uri=${URLEncoder.encode(DISCORD_REDIRECT, "UTF-8")}" +
                    "&code_verifier=${URLEncoder.encode(discordVerifier, "UTF-8")}"
                val req = Request.Builder()
                    .url("https://discord.com/api/v10/oauth2/token")
                    .post(form.toRequestBody("application/x-www-form-urlencoded".toMediaType()))
                    .build()
                http.newCall(req).execute().use { resp ->
                    val body = resp.body?.string() ?: "{}"
                    val json = JSONObject(body)
                    val tok = json.optString("access_token")
                    if (resp.isSuccessful && tok.isNotEmpty()) {
                        prefs.edit().putString("discord_access", tok).apply()
                        withContext(Dispatchers.Main) {
                            discordConnected = true
                            discordError = null
                            updateDiscordRpc()
                        }
                    } else {
                        withContext(Dispatchers.Main) { discordError = json.optString("error_description", "HTTP ${resp.code}") }
                    }
                }
            } catch (e: Exception) {
                withContext(Dispatchers.Main) { discordError = e.message }
            }
        }
    }

    fun updateDiscordRpc() {
        if (!discordConnected || !discordRpcEnabled) return
        val access = prefs.getString("discord_access", "") ?: return
        val tr = currentTrack ?: return
        if (!isPlaying || access.isEmpty()) return
        val mode = discordStatusDisplay
        scope.launch(Dispatchers.IO) {
            try {
                val now = System.currentTimeMillis()
                val activity = JSONObject().apply {
                    put("name", "Cpotify")
                    put("type", 2)
                    put("status_display_type", mode)
                    put("platform", "android")
                    put("created_at", now)
                    put("application_id", DISCORD_APP_ID)
                    put("details", tr.title.take(120))
                    put("state", tr.artist.take(120))
                }
                val payload = JSONObject().put("activities", JSONArray().put(activity))
                val req = Request.Builder()
                    .url("https://discord.com/api/v10/users/@me/headless-sessions")
                    .header("Authorization", "Bearer $access")
                    .post(payload.toString().toRequestBody("application/json".toMediaType()))
                    .build()
                http.newCall(req).execute().close()
            } catch (_: Exception) {}
        }
    }

    fun performSearch(query: String = searchQuery) {
        val q = query.trim()
        if (q.isEmpty()) return
        searchLoading = true
        scope.launch(Dispatchers.IO) {
            val out = mutableListOf<TrackItem>()
            try {
                val req = Request.Builder()
                    .url("https://api.deezer.com/search?limit=20&q=${URLEncoder.encode(q, "UTF-8")}")
                    .build()
                http.newCall(req).execute().use { resp ->
                    val arr = JSONObject(resp.body?.string() ?: "{}").optJSONArray("data") ?: JSONArray()
                    for (i in 0 until arr.length()) {
                        val o = arr.getJSONObject(i)
                        val id = o.optLong("id").toString()
                        val title = o.optString("title")
                        val artist = o.optJSONObject("artist")?.optString("name") ?: ""
                        val album = o.optJSONObject("album")?.optString("title") ?: ""
                        val art = o.optJSONObject("album")?.optString("cover_medium") ?: ""
                        val prev = o.optString("preview")
                        val dur = o.optLong("duration") * 1000L
                        out.add(TrackItem(id, "spotify:track:$id", title, artist, album, art, prev, dur))
                    }
                }
            } catch (_: Exception) {}
            withContext(Dispatchers.Main) {
                searchTracks.clear()
                searchTracks.addAll(out)
                searchLoading = false
            }
        }
    }

    fun playTrack(track: TrackItem) {
        currentTrack = track
        syncedLyrics.clear()
        if (track.previewUrl.isNotEmpty()) {
            player.setMediaItem(MediaItem.fromUri(track.previewUrl))
            player.prepare()
            player.play()
        }
        fetchLyrics(track)
        updateDiscordRpc()
    }

    fun togglePlayPause() {
        if (player.isPlaying) player.pause() else player.play()
    }

    fun toggleLike(track: TrackItem) {
        val idx = likedTracks.indexOfFirst { it.id == track.id }
        if (idx >= 0) likedTracks.removeAt(idx) else likedTracks.add(0, track)
    }

    fun shareUrl(track: TrackItem): String = "$API_BASE/track/${track.id}"

    private fun fetchLyrics(track: TrackItem) {
        scope.launch(Dispatchers.IO) {
            try {
                val q = URLEncoder.encode("${track.artist} ${track.title}", "UTF-8")
                val req = Request.Builder().url("https://lrclib.net/api/search?q=$q").build()
                http.newCall(req).execute().use { resp ->
                    val arr = JSONArray(resp.body?.string() ?: "[]")
                    for (i in 0 until arr.length()) {
                        val lrc = arr.getJSONObject(i).optString("syncedLyrics")
                        if (lrc.isNotBlank()) {
                            val parsed = parseLrc(lrc)
                            withContext(Dispatchers.Main) {
                                syncedLyrics.clear()
                                syncedLyrics.addAll(parsed)
                            }
                            break
                        }
                    }
                }
            } catch (_: Exception) {}
        }
    }

    private fun parseLrc(raw: String): List<LyricLine> {
        val regex = Regex("^\\[(\\d+):(\\d+(?:\\.\\d+)?)\\]\\s*(.*)$")
        return raw.lines().mapNotNull { line ->
            val m = regex.matchEntire(line.trim()) ?: return@mapNotNull null
            val t = m.groupValues[1].toDouble() * 60.0 + m.groupValues[2].toDouble()
            val txt = m.groupValues[3].trim()
            if (txt.isEmpty()) null else LyricLine(t, txt)
        }.sortedBy { it.timeSec }
    }

    fun refreshFriends() {
        scope.launch(Dispatchers.IO) {
            val loaded = mutableListOf<FriendItem>()
            try {
                val req = Request.Builder().url("$API_BASE/api/v1/leaderboard?period=all_time").build()
                http.newCall(req).execute().use { resp ->
                    val entries = JSONObject(resp.body?.string() ?: "{}").optJSONArray("entries") ?: JSONArray()
                    for (i in 0 until entries.length()) {
                        val e = entries.getJSONObject(i)
                        val uname = e.optString("username", "User")
                        if (!uname.equals(username, ignoreCase = true)) {
                            loaded.add(
                                FriendItem(
                                    id = e.optString("sc_user_id", i.toString()),
                                    username = uname,
                                    avatarUrl = e.optString("avatar_url"),
                                    plays = e.optInt("plays"),
                                    minutes = e.optInt("total_minutes"),
                                )
                            )
                        }
                    }
                }
            } catch (_: Exception) {}
            withContext(Dispatchers.Main) {
                friends.clear()
                friends.addAll(loaded)
            }
        }
    }

    fun togglePin(id: String) {
        pinnedIds = if (id in pinnedIds) pinnedIds - id else pinnedIds + id
        prefs.edit().putStringSet("pinned_friends", pinnedIds).apply()
    }

    fun toggleBlock(id: String) {
        blockedIds = if (id in blockedIds) blockedIds - id else blockedIds + id
        prefs.edit().putStringSet("blocked_friends", blockedIds).apply()
    }

    private fun roomHash(peerId: String): String {
        val pair = listOf(username.lowercase(), peerId.lowercase()).sorted().joinToString(":")
        return MessageDigest.getInstance("SHA-256")
            .digest("cpotify-dm-v1:$pair".toByteArray())
            .joinToString("") { "%02x".format(it) }
    }

    fun openChat(friend: FriendItem) {
        selectedFriend = friend
        chatMessages.clear()
        chatPollJob?.cancel()
        val room = roomHash(friend.id)
        chatPollJob = scope.launch {
            while (true) {
                fetchMessages(room)
                delay(2500)
            }
        }
    }

    private suspend fun fetchMessages(room: String) = withContext(Dispatchers.IO) {
        try {
            val req = Request.Builder().url("$API_BASE/api/chat/$room").build()
            http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext
                val arr = JSONArray(resp.body?.string() ?: "[]")
                val list = mutableListOf<ChatMessage>()
                for (i in 0 until arr.length()) {
                    val m = arr.getJSONObject(i)
                    val iv = m.optString("iv")
                    val hex = m.optString("data")
                    val bytes = hex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
                    val obj = JSONObject(String(bytes, Charsets.UTF_8))
                    val from = obj.optString("from")
                    val text = obj.optString("text")
                    val img = if (text.startsWith("CPOTIFY_IMG::")) text.removePrefix("CPOTIFY_IMG::") else null
                    val shared = if (text.startsWith("CPOTIFY_TRACK::")) {
                        val j = JSONObject(text.removePrefix("CPOTIFY_TRACK::"))
                        TrackItem(
                            id = j.optString("id"),
                            uri = j.optString("uri"),
                            title = j.optString("title"),
                            artist = j.optString("artist"),
                            album = "",
                            art = j.optString("art"),
                        )
                    } else null
                    list.add(
                        ChatMessage(
                            id = iv,
                            sender = from,
                            own = from.equals(username, ignoreCase = true),
                            text = if (img == null && shared == null) text else "",
                            imageUrl = img,
                            sharedTrack = shared,
                        )
                    )
                }
                withContext(Dispatchers.Main) {
                    chatMessages.clear()
                    chatMessages.addAll(list)
                }
            }
        } catch (_: Exception) {}
    }

    fun sendChatText(peerId: String, text: String) {
        val clean = text.trim()
        if (clean.isEmpty()) return
        val room = roomHash(peerId)
        scope.launch(Dispatchers.IO) {
            try {
                val payload = JSONObject()
                    .put("from", username)
                    .put("text", clean)
                    .put("ts", System.currentTimeMillis() / 1000.0)
                    .toString()
                    .toByteArray(Charsets.UTF_8)
                val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }
                val dataHex = payload.joinToString("") { "%02x".format(it) }
                val body = JSONObject().put("iv", iv).put("data", dataHex).toString()
                val req = Request.Builder()
                    .url("$API_BASE/api/chat/$room")
                    .post(body.toRequestBody("application/json".toMediaType()))
                    .build()
                http.newCall(req).execute().close()
                fetchMessages(room)
            } catch (_: Exception) {}
        }
    }

    fun sendTrackToFriend(friend: FriendItem, track: TrackItem) {
        val j = JSONObject()
            .put("id", track.id)
            .put("uri", track.uri)
            .put("title", track.title)
            .put("artist", track.artist)
            .put("art", track.art)
        sendChatText(friend.id, "CPOTIFY_TRACK::$j")
    }

    fun createJam() {
        jamStatus = "Подключаемся к Jam…"
        connectJamWs { socket ->
            socket.send(JSONObject().put("type", "jam_create").put("is_playing", isPlaying).toString())
        }
    }

    fun joinJam(code: String) {
        val c = code.trim().uppercase()
        if (c.length != 6) return
        jamStatus = "Входим в $c…"
        connectJamWs { socket ->
            socket.send(JSONObject().put("type", "jam_join").put("code", c).toString())
        }
    }

    private fun connectJamWs(onOpenAction: (WebSocket) -> Unit) {
        ws?.close(1000, null)
        val req = Request.Builder().url(WS_URL).build()
        ws = http.newWebSocket(req, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                webSocket.send(
                    JSONObject()
                        .put("type", "identify")
                        .put("username", username)
                        .put("share_presence", !ghostMode)
                        .toString()
                )
                onOpenAction(webSocket)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                try {
                    val j = JSONObject(text)
                    val code = j.optString("code")
                    if (code.isNotEmpty()) {
                        scope.launch {
                            jamCode = code
                            jamStatus = "В комнате $code"
                        }
                    }
                } catch (_: Exception) {}
            }
        })
    }
}
