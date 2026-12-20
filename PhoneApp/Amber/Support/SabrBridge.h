#ifndef SabrBridge_h
#define SabrBridge_h
#include <stdint.h>
int32_t amber_sabr_download(const char *video_id, const char *output);
int32_t amber_sabr_preview(const char *video_id, const char *output);
int32_t amber_sabr_stream(const char *video_id, const char *output);
int32_t amber_direct_stream(const char *media_url, const char *user_agent, const char *output, int64_t content_length);
int32_t amber_file_stream_start(const char *output, int64_t content_length);
void amber_file_stream_update(int32_t port, int64_t available, int32_t finished);
int32_t amber_sabr_stream_status(int32_t port);
void amber_sabr_stream_cancel(int32_t token);
int32_t amber_sabr_download_start(const char *video_id, const char *output);
char *amber_webdav_list(const char *base, const char *user, const char *password);
void amber_webdav_free(char *pointer);
char *amber_spotify_playlist(const char *input);
char *amber_spotify_match(const char *request);
char *amber_spotify_account(const char *request);
void amber_spotify_free(char *pointer);
#endif
