use std::ffi::{CStr, CString};
use std::fs::{self, File};
use std::io::{BufWriter, Cursor, Write};
use std::os::raw::c_char;
use std::path::{Path, PathBuf};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use base64::Engine as _;
use parking_lot::Mutex;
use ring::digest;
use ring::rand::{SecureRandom, SystemRandom};
use rustify_core::{actions, catalog, ApiClient, AudioCache, Pathfinder, SpClient};
use serde::{Deserialize, Serialize};
use symphonia::core::audio::SampleBuffer;
use symphonia::core::codecs::DecoderOptions;
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::FormatOptions;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;

const SPOTIFY_CLIENT_ID: &str = "65b708073fc0480ea92a077233ca87bd";
const REDIRECT_URI: &str = "http://127.0.0.1:8898/login";
const SPOTIFY_SCOPES: &str = "user-read-private user-read-email user-library-read user-library-modify playlist-read-private playlist-read-collaborative playlist-modify-public playlist-modify-private user-read-recently-played user-top-read user-follow-read user-follow-modify streaming";

#[derive(Debug, Clone, Serialize, Deserialize)]
struct StoredSession {
    access_token: String,
    refresh_token: String,
    expires_at: u64,
}

#[derive(Debug, Clone)]
enum OAuthPollState {
    Idle,
    Pending,
    Done,
    Error(String),
}

struct AppState {
    rt: tokio::runtime::Runtime,
    data_dir: PathBuf,
    audio_cache: AudioCache,
    wav_dir: PathBuf,
    session: Mutex<Option<StoredSession>>,
    api_pool: Mutex<Option<(String, ApiClient)>>,
    oauth_state: Mutex<OAuthPollState>,
    http: reqwest::Client,
}

static STATE: OnceLock<Arc<AppState>> = OnceLock::new();

fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

fn state() -> Option<&'static Arc<AppState>> {
    STATE.get()
}

fn session_path(data_dir: &Path) -> PathBuf {
    data_dir.join("session.json")
}

fn load_session_from_disk(data_dir: &Path) -> Option<StoredSession> {
    let raw = fs::read_to_string(session_path(data_dir)).ok()?;
    serde_json::from_str(&raw).ok()
}

fn save_session_to_disk(data_dir: &Path, s: &StoredSession) {
    if let Ok(raw) = serde_json::to_string_pretty(s) {
        let _ = fs::write(session_path(data_dir), raw);
    }
}

fn to_c_string(s: String) -> *mut c_char {
    let clean = s.replace('\0', "");
    CString::new(clean)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

fn json_err(msg: impl Into<String>) -> *mut c_char {
    let v = serde_json::json!({
        "ok": false,
        "error": msg.into()
    });
    to_c_string(v.to_string())
}

fn c_str_to_string(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .ok()
        .map(str::to_owned)
}

fn random_b64url(len: usize) -> String {
    let rng = SystemRandom::new();
    let mut buf = vec![0u8; len];
    let _ = rng.fill(&mut buf);
    base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(buf)
}

fn pkce_challenge(verifier: &str) -> String {
    let hash = digest::digest(&digest::SHA256, verifier.as_bytes());
    base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(hash.as_ref())
}

impl AppState {
    async fn valid_token(&self) -> Result<String, String> {
        let current = self.session.lock().clone();
        let Some(sess) = current else {
            return Err("Требуется вход в Spotify".into());
        };
        if sess.expires_at > now_unix() + 120 && !sess.access_token.is_empty() {
            return Ok(sess.access_token);
        }
        if sess.refresh_token.is_empty() {
            return Err("Сессия истекла, войдите снова".into());
        }
        let refreshed = self.refresh_token(&sess.refresh_token).await?;
        *self.session.lock() = Some(refreshed.clone());
        save_session_to_disk(&self.data_dir, &refreshed);
        Ok(refreshed.access_token)
    }

    async fn refresh_token(&self, refresh_token: &str) -> Result<StoredSession, String> {
        let params = [
            ("grant_type", "refresh_token"),
            ("refresh_token", refresh_token),
            ("client_id", SPOTIFY_CLIENT_ID),
        ];
        let resp = self
            .http
            .post("https://accounts.spotify.com/api/token")
            .form(&params)
            .send()
            .await
            .map_err(|e| format!("Ошибка сети при обновлении токена: {e}"))?;
        if !resp.status().is_success() {
            return Err(format!("Spotify token refresh HTTP {}", resp.status()));
        }
        let v: serde_json::Value = resp
            .json()
            .await
            .map_err(|e| format!("Некорректный JSON токена: {e}"))?;
        let access_token = v["access_token"]
            .as_str()
            .unwrap_or_default()
            .to_string();
        if access_token.is_empty() {
            return Err("Пустой access_token".into());
        }
        let new_refresh = v["refresh_token"]
            .as_str()
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
            .unwrap_or_else(|| refresh_token.to_string());
        let expires_in = v["expires_in"].as_u64().unwrap_or(3600);
        Ok(StoredSession {
            access_token,
            refresh_token: new_refresh,
            expires_at: now_unix() + expires_in,
        })
    }

    async fn exchange_code(&self, code: &str, verifier: &str) -> Result<StoredSession, String> {
        let params = [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", REDIRECT_URI),
            ("client_id", SPOTIFY_CLIENT_ID),
            ("code_verifier", verifier),
        ];
        let resp = self
            .http
            .post("https://accounts.spotify.com/api/token")
            .form(&params)
            .send()
            .await
            .map_err(|e| format!("Ошибка сети при обмене кода: {e}"))?;
        if !resp.status().is_success() {
            let status = resp.status();
            let txt = resp.text().await.unwrap_or_default();
            return Err(format!("Spotify token HTTP {status}: {txt}"));
        }
        let v: serde_json::Value = resp
            .json()
            .await
            .map_err(|e| format!("Некорректный JSON токена: {e}"))?;
        let access_token = v["access_token"]
            .as_str()
            .unwrap_or_default()
            .to_string();
        let refresh_token = v["refresh_token"]
            .as_str()
            .unwrap_or_default()
            .to_string();
        let expires_in = v["expires_in"].as_u64().unwrap_or(3600);
        if access_token.is_empty() {
            return Err("Пустой access_token".into());
        }
        Ok(StoredSession {
            access_token,
            refresh_token,
            expires_at: now_unix() + expires_in,
        })
    }

    async fn api_client(&self) -> Result<ApiClient, String> {
        let token = self.valid_token().await?;
        let mut guard = self.api_pool.lock();
        if let Some((ref tok, ref client)) = *guard {
            if tok == &token {
                return Ok(client.clone());
            }
        }
        let client = ApiClient::new(&token);
        *guard = Some((token, client.clone()));
        let warm = client.clone();
        self.rt.spawn(async move {
            SpClient::new(warm).warm_up().await;
        });
        Ok(client)
    }
}

#[derive(Serialize)]
struct TrackDto {
    uri: String,
    id: String,
    title: String,
    artist: String,
    album: String,
    art: String,
    duration_ms: u64,
}

#[derive(Serialize)]
struct PlaylistDto {
    uri: String,
    title: String,
    owner: String,
    art: String,
}

fn uri_id(uri: &str) -> String {
    uri.rsplit(':').next().unwrap_or(uri).to_string()
}

fn track_to_dto(t: &catalog::Track) -> TrackDto {
    let artist = if !t.artists.is_empty() {
        t.artists
            .iter()
            .map(|a| a.name.as_str())
            .collect::<Vec<_>>()
            .join(", ")
    } else {
        "Spotify".to_string()
    };
    TrackDto {
        uri: t.uri.clone(),
        id: uri_id(&t.uri),
        title: t.title.clone(),
        artist,
        album: t
            .album
            .as_ref()
            .map(|a| a.name.clone())
            .unwrap_or_default(),
        art: t.art.pick(300).or_else(|| t.art.best_url()).unwrap_or_default(),
        duration_ms: t.duration_ms,
    }
}

fn decode_to_wav(data: Vec<u8>, ext_hint: &str, out_path: &Path) -> Result<(), String> {
    let mss = MediaSourceStream::new(Box::new(Cursor::new(data)), Default::default());
    let mut hint = Hint::new();
    hint.with_extension(ext_hint);
    let probed = symphonia::default::get_probe()
        .format(
            &hint,
            mss,
            &FormatOptions::default(),
            &MetadataOptions::default(),
        )
        .map_err(|e| format!("Ошибка определения формата аудио: {e}"))?;
    let mut format = probed.format;
    let track = format
        .default_track()
        .ok_or_else(|| "В аудиопотоке нет дорожки".to_string())?;
    let track_id = track.id;
    let mut decoder = symphonia::default::get_codecs()
        .make(&track.codec_params, &DecoderOptions::default())
        .map_err(|e| format!("Ошибка создания декодера: {e}"))?;

    let mut sample_rate: u32 = track.codec_params.sample_rate.unwrap_or(44100);
    let mut channels: u16 = track
        .codec_params
        .channels
        .map(|c| c.count() as u16)
        .unwrap_or(2);

    let tmp_path = out_path.with_extension("wav.tmp");
    let file = File::create(&tmp_path).map_err(|e| format!("Не удалось создать wav: {e}"))?;
    let mut writer = BufWriter::new(file);
    // Reserve 44-byte WAV header
    writer
        .write_all(&[0u8; 44])
        .map_err(|e| format!("Ошибка записи WAV: {e}"))?;

    let mut data_bytes: u32 = 0;
    let mut sbuf: Option<SampleBuffer<i16>> = None;

    loop {
        let packet = match format.next_packet() {
            Ok(p) => p,
            Err(SymphoniaError::IoError(ref e))
                if e.kind() == std::io::ErrorKind::UnexpectedEof =>
            {
                break;
            }
            Err(SymphoniaError::ResetRequired) => continue,
            Err(_) => break,
        };
        if packet.track_id() != track_id {
            continue;
        }
        let decoded = match decoder.decode(&packet) {
            Ok(d) => d,
            Err(SymphoniaError::DecodeError(_)) => continue,
            Err(_) => break,
        };
        let spec = *decoded.spec();
        sample_rate = spec.rate;
        channels = spec.channels.count() as u16;
        let frames = decoded.capacity() as u64;
        if sbuf.is_none() || sbuf.as_ref().map(|b| b.capacity()).unwrap_or(0) < decoded.capacity() * channels as usize {
            sbuf = Some(SampleBuffer::<i16>::new(frames, spec));
        }
        if let Some(ref mut sb) = sbuf {
            sb.copy_interleaved_ref(decoded);
            for &s in sb.samples() {
                writer
                    .write_all(&s.to_le_bytes())
                    .map_err(|e| format!("Ошибка записи PCM: {e}"))?;
                data_bytes = data_bytes.saturating_add(2);
            }
        }
    }

    writer.flush().map_err(|e| format!("Flush error: {e}"))?;
    drop(writer);

    // Patch 44-byte RIFF/WAVE header
    let mut f = fs::OpenOptions::new()
        .write(true)
        .open(&tmp_path)
        .map_err(|e| format!("Не удалось обновить WAV заголовок: {e}"))?;
    let byte_rate = sample_rate * channels as u32 * 2;
    let block_align = channels * 2;
    let riff_size = 36u32.saturating_add(data_bytes);
    let mut hdr = [0u8; 44];
    hdr[0..4].copy_from_slice(b"RIFF");
    hdr[4..8].copy_from_slice(&riff_size.to_le_bytes());
    hdr[8..12].copy_from_slice(b"WAVE");
    hdr[12..16].copy_from_slice(b"fmt ");
    hdr[16..20].copy_from_slice(&16u32.to_le_bytes());
    hdr[20..22].copy_from_slice(&1u16.to_le_bytes()); // PCM
    hdr[22..24].copy_from_slice(&channels.to_le_bytes());
    hdr[24..28].copy_from_slice(&sample_rate.to_le_bytes());
    hdr[28..32].copy_from_slice(&byte_rate.to_le_bytes());
    hdr[32..34].copy_from_slice(&block_align.to_le_bytes());
    hdr[34..36].copy_from_slice(&16u16.to_le_bytes());
    hdr[36..40].copy_from_slice(b"data");
    hdr[40..44].copy_from_slice(&data_bytes.to_le_bytes());
    f.write_all(&hdr)
        .map_err(|e| format!("Ошибка записи WAV заголовка: {e}"))?;
    drop(f);

    fs::rename(&tmp_path, out_path).map_err(|e| format!("Rename wav error: {e}"))?;
    Ok(())
}

fn prune_wav_cache(dir: &Path, max_bytes: u64) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    let mut files: Vec<(PathBuf, u64, SystemTime)> = Vec::new();
    let mut total = 0u64;
    for ent in entries.flatten() {
        let p = ent.path();
        if p.extension().and_then(|s| s.to_str()) != Some("wav") {
            continue;
        }
        if let Ok(m) = ent.metadata() {
            let sz = m.len();
            let mt = m.modified().unwrap_or(UNIX_EPOCH);
            total = total.saturating_add(sz);
            files.push((p, sz, mt));
        }
    }
    if total <= max_bytes {
        return;
    }
    files.sort_by_key(|(_, _, mt)| *mt);
    for (p, sz, _) in files {
        if total <= max_bytes {
            break;
        }
        if fs::remove_file(&p).is_ok() {
            total = total.saturating_sub(sz);
        }
    }
}

fn render_callback_html(ok: bool, title: &str, subtitle: &str) -> String {
    let badge_bg = if ok { "rgba(255,140,87,0.14)" } else { "rgba(255,95,95,0.14)" };
    let badge_fg = if ok { "#ff8c57" } else { "#ff6b6b" };
    let badge_text = if ok { "Spotify подключен" } else { "Ошибка входа" };
    format!(
        r##"<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title} - Cpotify</title>
<style>
*{{box-sizing:border-box}}
html,body{{height:100%;margin:0}}
body{{background:radial-gradient(640px 380px at 50% 0%,rgba(255,140,87,.14),transparent 70%),#141210;color:#f4ece6;font-family:-apple-system,BlinkMacSystemFont,"SF Pro Display",system-ui,sans-serif;display:flex;align-items:center;justify-content:center;padding:24px}}
.card{{width:100%;max-width:420px;background:#1e1a17;border:1px solid #352d27;border-radius:24px;padding:30px 24px;text-align:center;box-shadow:0 24px 60px rgba(0,0,0,.45)}}
.pill{{display:inline-block;padding:5px 12px;border-radius:999px;background:{badge_bg};color:{badge_fg};font-size:12px;font-weight:600;margin-bottom:14px}}
h1{{margin:0 0 10px;font-size:23px;font-weight:700}}
p{{margin:0 0 22px;font-size:14.5px;line-height:1.5;color:#b8aba0}}
.btn{{width:100%;height:44px;border:none;border-radius:999px;background:#ff8c57;color:#331200;font:600 15px/1 -apple-system,system-ui,sans-serif;cursor:pointer}}
</style>
</head>
<body>
<main class="card">
  <div class="pill">{badge_text}</div>
  <h1>{title}</h1>
  <p>{subtitle}</p>
  <button class="btn" onclick="window.close()">Вернуться в Cpotify</button>
</main>
</body>
</html>"##
    )
}

#[no_mangle]
pub extern "C" fn cpotify_init(data_dir: *const c_char) -> i32 {
    if STATE.get().is_some() {
        return 1;
    }
    let Some(dir_str) = c_str_to_string(data_dir) else {
        return 0;
    };
    let dir = PathBuf::from(dir_str);
    let _ = fs::create_dir_all(&dir);
    let wav_dir = dir.join("wav_cache");
    let _ = fs::create_dir_all(&wav_dir);
    let audio_cache = AudioCache::new(dir.join("audio_cache"), 512 * 1024 * 1024);

    let rt = match tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .worker_threads(4)
        .build()
    {
        Ok(rt) => rt,
        Err(_) => return 0,
    };
    let http = reqwest::Client::builder()
        .timeout(Duration::from_secs(20))
        .build()
        .unwrap_or_else(|_| reqwest::Client::new());
    let saved = load_session_from_disk(&dir);
    let st = Arc::new(AppState {
        rt,
        data_dir: dir,
        audio_cache,
        wav_dir,
        session: Mutex::new(saved),
        api_pool: Mutex::new(None),
        oauth_state: Mutex::new(OAuthPollState::Idle),
        http,
    });
    let _ = STATE.set(st);
    1
}

#[no_mangle]
pub extern "C" fn cpotify_has_session() -> i32 {
    let Some(st) = state() else {
        return 0;
    };
    if st.rt.block_on(st.valid_token()).is_ok() {
        1
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn cpotify_logout() -> i32 {
    let Some(st) = state() else {
        return 0;
    };
    *st.session.lock() = None;
    *st.api_pool.lock() = None;
    let _ = fs::remove_file(session_path(&st.data_dir));
    1
}

#[no_mangle]
pub extern "C" fn cpotify_start_oauth_json() -> *mut c_char {
    let Some(st) = state().cloned() else {
        return json_err("Cpotify не инициализирован");
    };
    let verifier = random_b64url(64);
    let challenge = pkce_challenge(&verifier);
    let oauth_nonce = random_b64url(24);

    let mut auth_url = url::Url::parse("https://accounts.spotify.com/authorize").unwrap();
    auth_url
        .query_pairs_mut()
        .append_pair("client_id", SPOTIFY_CLIENT_ID)
        .append_pair("response_type", "code")
        .append_pair("redirect_uri", REDIRECT_URI)
        .append_pair("code_challenge_method", "S256")
        .append_pair("code_challenge", &challenge)
        .append_pair("state", &oauth_nonce)
        .append_pair("scope", SPOTIFY_SCOPES);

    *st.oauth_state.lock() = OAuthPollState::Pending;
    let st_bg = st.clone();
    let nonce_bg = oauth_nonce.clone();
    st.rt.spawn(async move {
        let listener = match TcpListener::bind("127.0.0.1:8898").await {
            Ok(l) => l,
            Err(e) => {
                *st_bg.oauth_state.lock() = OAuthPollState::Error(format!("Порт 8898 занят: {e}"));
                return;
            }
        };
        let deadline = tokio::time::Instant::now() + Duration::from_secs(300);
        loop {
            let accept = tokio::time::timeout_at(deadline, listener.accept()).await;
            let Ok(Ok((mut socket, _))) = accept else {
                *st_bg.oauth_state.lock() = OAuthPollState::Error("Время ожидания входа истекло".into());
                return;
            };
            let mut buf = vec![0u8; 8192];
            let n = match tokio::time::timeout(Duration::from_secs(3), socket.read(&mut buf)).await {
                Ok(Ok(n)) if n > 0 => n,
                _ => continue,
            };
            let req = String::from_utf8_lossy(&buf[..n]);
            let first_line = req.lines().next().unwrap_or_default();
            let target = first_line.split_whitespace().nth(1).unwrap_or("/");
            if !target.starts_with("/login") {
                let _ = socket
                    .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                    .await;
                continue;
            }
            let full_url = format!("http://127.0.0.1:8898{target}");
            let parsed = url::Url::parse(&full_url).ok();
            let mut code: Option<String> = None;
            let mut got_state: Option<String> = None;
            if let Some(u) = parsed {
                for (k, v) in u.query_pairs() {
                    if k == "code" {
                        code = Some(v.into_owned());
                    } else if k == "state" {
                        got_state = Some(v.into_owned());
                    }
                }
            }
            let ok_code = code.filter(|_| got_state.as_deref() == Some(nonce_bg.as_str()));
            let (status, html) = if ok_code.is_some() {
                (
                    "200 OK",
                    render_callback_html(
                        true,
                        "Вход выполнен",
                        "Аккаунт Spotify подключен. Можно вернуться в Cpotify.",
                    ),
                )
            } else {
                (
                    "400 Bad Request",
                    render_callback_html(
                        false,
                        "Вход отменен",
                        "Авторизация не завершена. Вернись в Cpotify и попробуй снова.",
                    ),
                )
            };
            let reply = format!(
                "HTTP/1.1 {status}\r\nContent-Type: text/html; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: {}\r\n\r\n{html}",
                html.len()
            );
            let _ = socket.write_all(reply.as_bytes()).await;

            if let Some(code) = ok_code {
                match st_bg.exchange_code(&code, &verifier).await {
                    Ok(sess) => {
                        *st_bg.session.lock() = Some(sess.clone());
                        save_session_to_disk(&st_bg.data_dir, &sess);
                        *st_bg.oauth_state.lock() = OAuthPollState::Done;
                    }
                    Err(e) => {
                        *st_bg.oauth_state.lock() = OAuthPollState::Error(e);
                    }
                }
                return;
            } else {
                *st_bg.oauth_state.lock() = OAuthPollState::Error("Вход отменен".into());
                return;
            }
        }
    });

    to_c_string(
        serde_json::json!({
            "ok": true,
            "url": auth_url.as_str()
        })
        .to_string(),
    )
}

#[no_mangle]
pub extern "C" fn cpotify_poll_oauth_json() -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let s = st.oauth_state.lock().clone();
    let v = match s {
        OAuthPollState::Idle => serde_json::json!({ "status": "idle" }),
        OAuthPollState::Pending => serde_json::json!({ "status": "pending" }),
        OAuthPollState::Done => serde_json::json!({ "status": "ok" }),
        OAuthPollState::Error(e) => serde_json::json!({ "status": "error", "error": e }),
    };
    to_c_string(v.to_string())
}

#[no_mangle]
pub extern "C" fn cpotify_get_home_json() -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let res: Result<serde_json::Value, String> = st.rt.block_on(async {
        let api = st.api_client().await?;
        let sp = SpClient::new(api.clone());
        let pf = Pathfinder::new(api.clone());

        let (prof_res, liked_res, lib_res, rec_res) = tokio::join!(
            actions::load_profile(&api),
            catalog::load_liked_songs_for(&sp, &api, None),
            catalog::load_library_v3(&pf, None),
            catalog::load_recents(&pf, 0, 20),
        );

        let user = prof_res.ok().map(|p| {
            serde_json::json!({
                "name": if !p.display_name.is_empty() { p.display_name } else { p.username },
                "avatar": p.avatar.pick(300).or_else(|| p.avatar.best_url()).unwrap_or_default(),
            })
        });

        let liked: Vec<TrackDto> = liked_res
            .map(|p| p.tracks.iter().map(track_to_dto).collect())
            .unwrap_or_default();

        let playlists: Vec<PlaylistDto> = lib_res
            .map(|lib| {
                lib.items
                    .iter()
                    .filter(|it| matches!(it.kind, catalog::LibraryKind::Playlist | catalog::LibraryKind::Album))
                    .map(|it| PlaylistDto {
                        uri: it.uri.clone(),
                        title: it.name.clone(),
                        owner: it.subtitle.clone(),
                        art: it.art.pick(300).or_else(|| it.art.best_url()).unwrap_or_default(),
                    })
                    .collect()
            })
            .unwrap_or_default();

        let recents: Vec<TrackDto> = if let Ok(rec) = rec_res {
            let uris: Vec<String> = rec
                .items
                .iter()
                .filter(|it| it.uri.starts_with("spotify:track:"))
                .map(|it| it.uri.clone())
                .collect();
            if uris.is_empty() {
                Vec::new()
            } else {
                catalog::load_tracks(&api, &uris)
                    .await
                    .iter()
                    .map(track_to_dto)
                    .collect()
            }
        } else {
            Vec::new()
        };

        Ok(serde_json::json!({
            "ok": true,
            "user": user,
            "liked": liked,
            "playlists": playlists,
            "recents": recents,
        }))
    });

    match res {
        Ok(v) => to_c_string(v.to_string()),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn cpotify_search_json(query: *const c_char) -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let q = c_str_to_string(query).unwrap_or_default();
    if q.trim().is_empty() {
        return to_c_string(
            serde_json::json!({ "ok": true, "tracks": [], "playlists": [] }).to_string(),
        );
    }
    let res: Result<serde_json::Value, String> = st.rt.block_on(async {
        let api = st.api_client().await?;
        let pf = Pathfinder::new(api);
        let data = catalog::load_search(&pf, &q)
            .await
            .map_err(|e| format!("Ошибка поиска: {e}"))?;
        let tracks: Vec<TrackDto> = data.tracks.iter().map(track_to_dto).collect();
        let playlists: Vec<PlaylistDto> = data
            .playlists
            .iter()
            .map(|c| PlaylistDto {
                uri: c.uri.clone(),
                title: c.title.clone(),
                owner: c.subtitle.clone(),
                art: c.art.pick(300).or_else(|| c.art.best_url()).unwrap_or_default(),
            })
            .collect();
        Ok(serde_json::json!({
            "ok": true,
            "tracks": tracks,
            "playlists": playlists,
        }))
    });
    match res {
        Ok(v) => to_c_string(v.to_string()),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn cpotify_get_playlist_json(uri: *const c_char) -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let Some(uri_str) = c_str_to_string(uri) else {
        return json_err("Пустой URI плейлиста");
    };
    let res: Result<serde_json::Value, String> = st.rt.block_on(async {
        let api = st.api_client().await?;
        let sp = SpClient::new(api.clone());
        let page = catalog::load_playlist(&sp, &api, &uri_str)
            .await
            .map_err(|e| format!("Ошибка загрузки плейлиста: {e}"))?;
        let tracks: Vec<TrackDto> = page.tracks.iter().map(track_to_dto).collect();
        Ok(serde_json::json!({
            "ok": true,
            "uri": page.uri,
            "title": page.title,
            "owner": if !page.owner.is_empty() { page.owner } else { "Spotify".into() },
            "art": page.art.pick(640).or_else(|| page.art.best_url()).unwrap_or_default(),
            "tracks": tracks,
        }))
    });
    match res {
        Ok(v) => to_c_string(v.to_string()),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn cpotify_get_lyrics_json(
    artist: *const c_char,
    title: *const c_char,
    duration_ms: u64,
) -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let artist_s = c_str_to_string(artist).unwrap_or_default();
    let title_s = c_str_to_string(title).unwrap_or_default();
    let res: Result<serde_json::Value, String> = st.rt.block_on(async {
        let mut u = url::Url::parse("https://lrclib.net/api/get").unwrap();
        u.query_pairs_mut()
            .append_pair("artist_name", &artist_s)
            .append_pair("track_name", &title_s);
        if duration_ms > 0 {
            u.query_pairs_mut()
                .append_pair("duration", &(duration_ms / 1000).to_string());
        }
        let resp = st
            .http
            .get(u)
            .header("User-Agent", "Cpotify/1.0")
            .send()
            .await
            .map_err(|e| format!("{e}"))?;
        if resp.status().is_success() {
            let v: serde_json::Value = resp.json().await.map_err(|e| format!("{e}"))?;
            return Ok(serde_json::json!({
                "ok": true,
                "synced": v["syncedLyrics"].as_str().unwrap_or_default(),
                "plain": v["plainLyrics"].as_str().unwrap_or_default(),
            }));
        }
        Ok(serde_json::json!({ "ok": true, "synced": "", "plain": "" }))
    });
    match res {
        Ok(v) => to_c_string(v.to_string()),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn cpotify_prepare_audio_json(track_uri: *const c_char) -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let Some(uri_raw) = c_str_to_string(track_uri) else {
        return json_err("Пустой URI трека");
    };
    let track_uri = if uri_raw.starts_with("spotify:") {
        uri_raw
    } else {
        format!("spotify:track:{uri_raw}")
    };
    let safe_id: String = uri_id(&track_uri)
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '_' })
        .collect();
    let wav_path = st.wav_dir.join(format!("{safe_id}.wav"));

    if wav_path.metadata().map(|m| m.len() > 1024).unwrap_or(false) {
        return to_c_string(
            serde_json::json!({
                "ok": true,
                "path": wav_path.to_string_lossy(),
                "cached": true
            })
            .to_string(),
        );
    }

    let res: Result<String, String> = st.rt.block_on(async {
        let (fmt, raw_bytes) = if let Some((f, b)) = st.audio_cache.get(&track_uri) {
            (f, Arc::new(b))
        } else {
            let api = st.api_client().await?;
            let sp = SpClient::new(api);
            sp.fetch_decrypted_ogg_cached(&track_uri, Some(&st.audio_cache))
                .await
                .map_err(|e| format!("Ошибка загрузки трека Spotify: {e}"))?
        };
        let ext = if matches!(fmt, 16 | 22) { "flac" } else { "ogg" };
        let out_wav = wav_path.clone();
        let wav_dir = st.wav_dir.clone();
        tokio::task::spawn_blocking(move || {
            decode_to_wav(raw_bytes.as_ref().clone(), ext, &out_wav)?;
            prune_wav_cache(&wav_dir, 400 * 1024 * 1024);
            Ok::<_, String>(out_wav.to_string_lossy().into_owned())
        })
        .await
        .map_err(|e| format!("Decode task failed: {e}"))?
    });

    match res {
        Ok(path) => to_c_string(
            serde_json::json!({
                "ok": true,
                "path": path,
                "cached": false
            })
            .to_string(),
        ),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn cpotify_get_wave_json(seed_uri: *const c_char) -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let seed = c_str_to_string(seed_uri).unwrap_or_default();
    if seed.trim().is_empty() {
        return json_err("Нет трека для старта волны");
    }
    let res: Result<serde_json::Value, String> = st.rt.block_on(async {
        let api = st.api_client().await?;
        let sp = SpClient::new(api.clone());
        let tracks = catalog::load_autoplay(&sp, &api, &seed, &seed)
            .await
            .map_err(|e| format!("Ошибка Моей волны: {e}"))?;
        let dtos: Vec<TrackDto> = tracks.iter().map(track_to_dto).collect();
        Ok(serde_json::json!({ "ok": true, "tracks": dtos }))
    });
    match res {
        Ok(v) => to_c_string(v.to_string()),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn cpotify_set_like_json(track_uri: *const c_char, liked: i32) -> *mut c_char {
    let Some(st) = state() else {
        return json_err("Not initialized");
    };
    let Some(uri) = c_str_to_string(track_uri) else {
        return json_err("Пустой URI трека");
    };
    let res: Result<(), String> = st.rt.block_on(async {
        let api = st.api_client().await?;
        if liked != 0 {
            actions::like_tracks(&api, &[uri])
                .await
                .map_err(|e| format!("Не удалось поставить лайк: {e}"))
        } else {
            actions::unlike_tracks(&api, &[uri])
                .await
                .map_err(|e| format!("Не удалось убрать лайк: {e}"))
        }
    });
    match res {
        Ok(()) => to_c_string(serde_json::json!({ "ok": true }).to_string()),
        Err(e) => json_err(e),
    }
}

#[no_mangle]
pub extern "C" fn cpotify_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}
