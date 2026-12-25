#ifndef SabrBridge_h
#define SabrBridge_h
#include <stdbool.h>
#include <stddef.h>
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
typedef struct AmberAnalyzer AmberAnalyzer;
AmberAnalyzer *amber_analysis_new(uint32_t rate);
void amber_analysis_push(AmberAnalyzer *handle, const float *interleaved, size_t frames);
char *amber_analysis_finish(AmberAnalyzer *handle);
void amber_analysis_free(char *text);
int32_t amber_vocals_remove(const char *model_path, const float *left, const float *right, size_t length, float *out_left, float *out_right);
uint32_t amber_vocals_progress(void);
void amber_vocals_cancel(void);
typedef struct AmberMixPlan AmberMixPlan;
bool amber_mix_configure(const char *beat_model, const char *vocal_model);
AmberMixPlan *amber_mix_plan(const char *outgoing, const char *incoming, const char *outgoing_text, const char *incoming_text, bool album_sequential, double outgoing_seconds, double incoming_seconds, bool allow_effects, uint32_t performance, uint32_t phrase_bars);
void amber_mix_info(const AmberMixPlan *plan, double *out);
void amber_mix_frame(const AmberMixPlan *plan, double progress, double fade_seconds, float *out);
bool amber_mix_render_tail(const AmberMixPlan *plan, const char *outgoing, double blend_start_seconds, const char *output);
void amber_mix_free(AmberMixPlan *plan);
size_t amber_mix_rank(const char *current, const char *candidates, const char *current_text, const char *candidate_texts, double crossfade_seconds, uint32_t *out, size_t capacity);
typedef struct AmberSound AmberSound;
AmberSound *amber_sound_new(uint32_t rate);
void amber_sound_set(AmberSound *sound, bool enhanced, uint32_t preset, float wet, const float *trims, bool spatial);
void amber_sound_head(AmberSound *sound, float yaw);
void amber_sound_flush(AmberSound *sound);
void amber_sound_process(AmberSound *sound, float *left, float *right, size_t frames);
void amber_sound_free(AmberSound *sound);
#endif
