#ifndef ZEUS_UTILS_H
#define ZEUS_UTILS_H

#include <stddef.h>
#include <stdint.h>

typedef struct ZeusScrollConfig {
    int32_t reverse_vertical;
    int32_t reverse_horizontal;
    int32_t linear_scroll;
    double linear_lines;
    uint32_t sideways_modifier_mask;
    int32_t smooth_scroll;
    double smooth_speed;
    double smooth_response;
    int32_t reduce_motion;
    int32_t excluded_app;
} ZeusScrollConfig;

typedef struct ZeusScrollOutput {
    double delta_y;
    double delta_x;
    int32_t changed;
} ZeusScrollOutput;

typedef struct ZeusScrollStep {
    double delta_y;
    double delta_x;
    int32_t still_active;
} ZeusScrollStep;

typedef struct ZeusQuitVerdict {
    int32_t action;
    double progress;
} ZeusQuitVerdict;

typedef struct ZeusRect {
    double x;
    double y;
    double width;
    double height;
} ZeusRect;

ZeusScrollOutput zeus_utils_transform_scroll(
    double raw_y,
    double raw_x,
    int32_t is_continuous,
    uint32_t modifiers,
    ZeusScrollConfig cfg
);

int32_t zeus_utils_scroll_zoom_step(
    double raw_y,
    int32_t is_continuous,
    uint32_t modifiers,
    uint32_t zoom_modifier_mask,
    int32_t excluded_app
);

typedef struct ZeusSmoothScrollBox ZeusSmoothScrollBox;
ZeusSmoothScrollBox *_Nonnull zeus_utils_smooth_new(void);
void zeus_utils_smooth_free(ZeusSmoothScrollBox *_Nullable ptr);
void zeus_utils_smooth_configure(ZeusSmoothScrollBox *_Nullable ptr, double speed, double response);
void zeus_utils_smooth_reset(ZeusSmoothScrollBox *_Nullable ptr);
ZeusScrollStep zeus_utils_smooth_add(ZeusSmoothScrollBox *_Nullable ptr, double ticks_y, double ticks_x, int32_t reduce_motion);
ZeusScrollStep zeus_utils_smooth_step(ZeusSmoothScrollBox *_Nullable ptr, double dt);

typedef struct ZeusMouseDebounceBox ZeusMouseDebounceBox;
ZeusMouseDebounceBox *_Nonnull zeus_utils_mouse_debounce_new(void);
void zeus_utils_mouse_debounce_free(ZeusMouseDebounceBox *_Nullable ptr);
void zeus_utils_mouse_debounce_reset(ZeusMouseDebounceBox *_Nullable ptr);
int32_t zeus_utils_mouse_debounce_down(ZeusMouseDebounceBox *_Nullable ptr, uint8_t button, double now_s, double window_ms);
int32_t zeus_utils_mouse_debounce_up(ZeusMouseDebounceBox *_Nullable ptr, uint8_t button);

typedef struct ZeusKeyDebounceBox ZeusKeyDebounceBox;
ZeusKeyDebounceBox *_Nonnull zeus_utils_key_debounce_new(void);
void zeus_utils_key_debounce_free(ZeusKeyDebounceBox *_Nullable ptr);
void zeus_utils_key_debounce_reset(ZeusKeyDebounceBox *_Nullable ptr);
int32_t zeus_utils_key_debounce_check(ZeusKeyDebounceBox *_Nullable ptr, uint16_t keycode, int32_t is_autorepeat, double now_s, double window_ms);

typedef struct ZeusSuperKeyBox ZeusSuperKeyBox;
ZeusSuperKeyBox *_Nonnull zeus_utils_super_key_new(void);
void zeus_utils_super_key_free(ZeusSuperKeyBox *_Nullable ptr);
void zeus_utils_super_key_reset(ZeusSuperKeyBox *_Nullable ptr);
int32_t zeus_utils_super_key_trigger_down(ZeusSuperKeyBox *_Nullable ptr, double now_s, int32_t excluded_app);
int32_t zeus_utils_super_key_other_down(ZeusSuperKeyBox *_Nullable ptr, int32_t excluded_app);
int32_t zeus_utils_super_key_trigger_up(ZeusSuperKeyBox *_Nullable ptr, double now_s, int32_t excluded_app);

typedef struct ZeusQuitProtectBox ZeusQuitProtectBox;
ZeusQuitProtectBox *_Nonnull zeus_utils_quit_protect_new(void);
void zeus_utils_quit_protect_free(ZeusQuitProtectBox *_Nullable ptr);
void zeus_utils_quit_protect_reset(ZeusQuitProtectBox *_Nullable ptr);
ZeusQuitVerdict zeus_utils_quit_protect_down(
    ZeusQuitProtectBox *_Nullable ptr,
    uint16_t keycode,
    int32_t is_autorepeat,
    uint32_t modifiers,
    double now_s,
    int32_t mode,
    double hold_ms,
    double double_window_ms,
    uint32_t required_extra_mod
);
void zeus_utils_quit_protect_up(ZeusQuitProtectBox *_Nullable ptr, uint16_t keycode);
void zeus_utils_quit_protect_cancel_hold(ZeusQuitProtectBox *_Nullable ptr);
ZeusQuitVerdict zeus_utils_quit_protect_tick(ZeusQuitProtectBox *_Nullable ptr, double now_s, double hold_ms);

typedef struct ZeusButtonGestureBox ZeusButtonGestureBox;
ZeusButtonGestureBox *_Nonnull zeus_utils_button_gesture_new(void);
void zeus_utils_button_gesture_free(ZeusButtonGestureBox *_Nullable ptr);
void zeus_utils_button_gesture_down(ZeusButtonGestureBox *_Nullable ptr, uint8_t button, double x, double y);
int32_t zeus_utils_button_gesture_drag(ZeusButtonGestureBox *_Nullable ptr, uint8_t button, double x, double y, double threshold_pt);
int32_t zeus_utils_button_gesture_up(ZeusButtonGestureBox *_Nullable ptr, uint8_t button);

typedef struct ZeusFocusMouseBox ZeusFocusMouseBox;
ZeusFocusMouseBox *_Nonnull zeus_utils_focus_mouse_new(void);
void zeus_utils_focus_mouse_free(ZeusFocusMouseBox *_Nullable ptr);
void zeus_utils_focus_mouse_reset(ZeusFocusMouseBox *_Nullable ptr);
uint64_t zeus_utils_focus_mouse_update(ZeusFocusMouseBox *_Nullable ptr, uint64_t hovered_window, double now_s, double delay_ms, int32_t suppressed);

typedef struct ZeusSnippetRingBox ZeusSnippetRingBox;
ZeusSnippetRingBox *_Nonnull zeus_utils_snippet_ring_new(void);
void zeus_utils_snippet_ring_free(ZeusSnippetRingBox *_Nullable ptr);
void zeus_utils_snippet_ring_clear(ZeusSnippetRingBox *_Nullable ptr);
void zeus_utils_snippet_ring_push(ZeusSnippetRingBox *_Nullable ptr, uint32_t scalar);
int32_t zeus_utils_snippet_ring_match(const ZeusSnippetRingBox *_Nullable ptr, const uint8_t *_Nullable triggers_ptr, size_t triggers_len, int32_t *_Nullable out_chars);

ZeusRect zeus_utils_snap_frame(int32_t zone, ZeusRect visible, double gap);
int32_t zeus_utils_edge_snap_zone(double px, double py, ZeusRect visible, double edge_margin, double corner_size);
ZeusRect zeus_utils_move_frame_display(ZeusRect window, ZeusRect from_display, ZeusRect to_display);
int32_t zeus_utils_dock_cycle_next(int32_t count, int32_t current);

typedef struct {
    double temp_c;
    double fraction;
} ZeusFanCurvePoint;

typedef struct {
    double target_rpm;
    double fraction;
    int32_t release_to_auto;
    int32_t safety_tripped;
} ZeusFanEvalResult;

typedef struct ZeusFanControllerBox ZeusFanControllerBox;
ZeusFanControllerBox *_Nonnull zeus_utils_fan_new(void);
void zeus_utils_fan_free(ZeusFanControllerBox *_Nullable ptr);
void zeus_utils_fan_reset(ZeusFanControllerBox *_Nullable ptr);
void zeus_utils_fan_configure(ZeusFanControllerBox *_Nullable ptr, int32_t mode, double manual_rpm, double hysteresis_c, double safety_cutoff_c, double stale_timeout_s);
void zeus_utils_fan_set_curve(ZeusFanControllerBox *_Nullable ptr, const ZeusFanCurvePoint *_Nullable points, size_t count);
ZeusFanEvalResult zeus_utils_fan_eval(ZeusFanControllerBox *_Nullable ptr, double temp_c, double sensor_age_s, double min_rpm, double max_rpm);

typedef struct ZeusTelemetryRingBox ZeusTelemetryRingBox;
ZeusTelemetryRingBox *_Nonnull zeus_utils_telemetry_ring_new(void);
void zeus_utils_telemetry_ring_free(ZeusTelemetryRingBox *_Nullable ptr);
void zeus_utils_telemetry_ring_clear(ZeusTelemetryRingBox *_Nullable ptr);
void zeus_utils_telemetry_ring_reset_session(ZeusTelemetryRingBox *_Nullable ptr);
void zeus_utils_telemetry_ring_push(
    ZeusTelemetryRingBox *_Nullable ptr,
    double cpu_pct,
    double gpu_pct,
    double mem_pct,
    double temp_c,
    double fan_rpm,
    double net_down_bps,
    double net_up_bps,
    uint64_t delta_down_bytes,
    uint64_t delta_up_bytes
);
size_t zeus_utils_telemetry_ring_copy(const ZeusTelemetryRingBox *_Nullable ptr, int32_t channel, double *_Nullable out_ptr, size_t max_len);
uint64_t zeus_utils_telemetry_ring_session_down(const ZeusTelemetryRingBox *_Nullable ptr);
uint64_t zeus_utils_telemetry_ring_session_up(const ZeusTelemetryRingBox *_Nullable ptr);

typedef struct {
    double cpu_percent;
    double gpu_percent;
    double fan_rpm;
    double temp_c;
    double memory_percent;
    uint64_t disk_low_bytes;
    double cooldown_s;
    uint32_t sustained_samples;
} ZeusAlertThresholds;

typedef struct {
    double cpu_percent;
    double gpu_percent;
    double fan_rpm;
    double temp_c;
    double memory_percent;
    int32_t memory_pressure_level;
    uint64_t disk_free_bytes;
    uint64_t disk_total_bytes;
    int32_t network_online;
} ZeusAlertSample;

typedef struct ZeusAlertEngineBox ZeusAlertEngineBox;
ZeusAlertEngineBox *_Nonnull zeus_utils_alert_engine_new(void);
void zeus_utils_alert_engine_free(ZeusAlertEngineBox *_Nullable ptr);
void zeus_utils_alert_engine_reset(ZeusAlertEngineBox *_Nullable ptr);
void zeus_utils_alert_engine_set_thresholds(ZeusAlertEngineBox *_Nullable ptr, ZeusAlertThresholds thresholds);
uint32_t zeus_utils_alert_engine_eval(ZeusAlertEngineBox *_Nullable ptr, ZeusAlertSample sample, int32_t enabled, double now_s);

int32_t zeus_utils_calc_eval(
    const uint8_t *_Nullable input_ptr,
    size_t input_len,
    uint8_t *_Nullable out_ptr,
    size_t out_cap,
    size_t *_Nullable out_written,
    double *_Nullable out_value
);
int32_t zeus_utils_unit_convert(
    const uint8_t *_Nullable input_ptr,
    size_t input_len,
    uint8_t *_Nullable out_ptr,
    size_t out_cap,
    size_t *_Nullable out_written,
    double *_Nullable out_value
);
size_t zeus_utils_emoji_search(
    const uint8_t *_Nullable query_ptr,
    size_t query_len,
    size_t limit,
    uint8_t *_Nullable out_ptr,
    size_t out_cap
);
int32_t zeus_utils_clean_url(
    const uint8_t *_Nullable input_ptr,
    size_t input_len,
    uint8_t *_Nullable out_ptr,
    size_t out_cap,
    size_t *_Nullable out_written,
    size_t *_Nullable out_stripped
);
size_t zeus_utils_parse_agent_logs(
    int32_t provider_kind,
    const uint8_t *_Nullable input_ptr,
    size_t input_len,
    uint8_t *_Nullable out_ptr,
    size_t out_cap
);

typedef struct ZeusOwnedBytes {
    uint8_t *_Nullable ptr;
    size_t len;
    size_t cap;
} ZeusOwnedBytes;

void zeus_utils_bytes_free(ZeusOwnedBytes buf);

uint64_t zeus_utils_dir_size_bytes(
    const uint8_t *_Nullable path_ptr,
    size_t path_len,
    const uint8_t *_Nullable allowed_root_ptr,
    size_t allowed_root_len
);

ZeusOwnedBytes zeus_utils_scan_cleaner(
    const uint8_t *_Nullable home_ptr,
    size_t home_len,
    const uint8_t *_Nullable installed_ids_ptr,
    size_t installed_ids_len,
    uint64_t min_age_days,
    uint64_t now_epoch_s
);

ZeusOwnedBytes zeus_utils_scan_app_leftovers(
    const uint8_t *_Nullable home_ptr,
    size_t home_len,
    const uint8_t *_Nullable bundle_id_ptr,
    size_t bundle_id_len,
    const uint8_t *_Nullable app_name_ptr,
    size_t app_name_len,
    uint64_t now_epoch_s
);

ZeusOwnedBytes zeus_utils_scan_messaging_downloads(
    const uint8_t *_Nullable home_ptr,
    size_t home_len,
    uint64_t min_age_days,
    uint64_t min_bytes,
    uint64_t now_epoch_s
);

#endif
