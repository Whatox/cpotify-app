#ifndef CPOTIFY_FFI_H
#define CPOTIFY_FFI_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int32_t cpotify_init(const char *data_dir);
int32_t cpotify_has_session(void);
int32_t cpotify_logout(void);

char *cpotify_start_oauth_json(void);
char *cpotify_poll_oauth_json(void);
char *cpotify_get_home_json(void);
char *cpotify_search_json(const char *query);
char *cpotify_get_playlist_json(const char *uri);
char *cpotify_get_lyrics_json(const char *artist, const char *title, uint64_t duration_ms);
char *cpotify_prepare_audio_json(const char *track_uri);
char *cpotify_get_wave_json(const char *seed_uri);
char *cpotify_set_like_json(const char *track_uri, int32_t liked);

void cpotify_free_string(char *ptr);

#ifdef __cplusplus
}
#endif

#endif
