#ifndef BMAP_CODECS_H
#define BMAP_CODECS_H

#include "bmap_protocol.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define BMAP_MAX_EQ_BANDS       3u
#define BMAP_EQ_MIN_VAL         (-10)
#define BMAP_EQ_MAX_VAL         (10)
#define BMAP_CNC_MIN_VAL        0u
#define BMAP_CNC_MAX_VAL        10u
#define BMAP_AUDIO_SETTINGS_LEN 5u
#define BMAP_MODE_CONFIG_40_LEN 40u
#define BMAP_MODE_CONFIG_48_LEN 48u
#define BMAP_MAX_NAME_BYTES     31u

typedef enum bmap_sidetone {
    BMAP_SIDETONE_OFF    = 0,
    BMAP_SIDETONE_HIGH   = 1,
    BMAP_SIDETONE_MEDIUM = 2,
    BMAP_SIDETONE_LOW    = 3
} bmap_sidetone_t;

typedef enum bmap_spatial {
    BMAP_SPATIAL_OFF  = 0,
    BMAP_SPATIAL_ROOM = 1,
    BMAP_SPATIAL_HEAD = 2
} bmap_spatial_t;

typedef enum bmap_anr {
    BMAP_ANR_OFF  = 0,
    BMAP_ANR_HIGH = 1,
    BMAP_ANR_WIND = 2,
    BMAP_ANR_LOW  = 3
} bmap_anr_t;

typedef enum bmap_source_type {
    BMAP_SOURCE_NONE      = 0,
    BMAP_SOURCE_BLUETOOTH = 1,
    BMAP_SOURCE_AUXILIARY = 2
} bmap_source_type_t;

typedef struct bmap_eq_band {
    uint8_t band_id;  /* 0=Bass, 1=Mid, 2=Treble */
    int8_t  min_val;
    int8_t  max_val;
    int8_t  current;
} bmap_eq_band_t;

typedef struct bmap_audio_settings {
    uint8_t        cnc_level;   /* 0=max ANC .. 10=most ambient */
    bool           auto_cnc;
    bmap_spatial_t spatial;
    bool           wind_block;
    bool           anc_toggle;
} bmap_audio_settings_t;

typedef struct bmap_mode_config {
    uint8_t        mode_idx;
    uint8_t        prompt_b1;
    uint8_t        prompt_b2;
    bool           editable;
    bool           configured;
    char           name[BMAP_MODE_NAME_SIZE];
    uint8_t        cnc_level;
    bool           auto_cnc;
    bmap_spatial_t spatial;
    bool           wind_block;
    bool           anc_toggle;
} bmap_mode_config_t;

typedef struct bmap_button_config {
    uint8_t  button_id;
    uint8_t  event;
    uint8_t  action;
    uint32_t supported_mask;
} bmap_button_config_t;

typedef struct bmap_source_info {
    bmap_source_type_t type;
    bool               has_mac;
    uint8_t            mac[6];
} bmap_source_info_t;

/* ── Shared Codecs ──────────────────────────────────────────────────────── */

bmap_status_t bmap_parse_battery(const uint8_t *payload, size_t len, uint8_t *out_percent);

bmap_status_t bmap_parse_firmware(
    const uint8_t *payload,
    size_t len,
    char *out_str,
    size_t out_cap
);

/* Product name GET [1.2]: leading flag byte payload[0], UTF-8 starts at payload[1]. */
bmap_status_t bmap_parse_product_name(
    const uint8_t *payload,
    size_t len,
    char *out_str,
    size_t out_cap
);

/* Product name SETGET [1.2]: raw UTF-8, max 31 bytes, no flag byte. */
bmap_status_t bmap_build_product_name(
    const char *name,
    uint8_t *out_buf,
    size_t out_cap,
    size_t *out_len
);

bmap_status_t bmap_parse_sidetone(const uint8_t *payload, size_t len, uint8_t *out_level);
bmap_status_t bmap_build_sidetone(uint8_t level, uint8_t out2[2]);

bmap_status_t bmap_parse_voice_prompts(
    const uint8_t *payload,
    size_t len,
    bool *out_enabled,
    uint8_t *out_language_id
);
void bmap_build_voice_prompts(bool enabled, uint8_t language_id, uint8_t out1[1]);

bmap_status_t bmap_parse_buttons(
    const uint8_t *payload,
    size_t len,
    bmap_button_config_t *out_cfg
);
void bmap_build_buttons(uint8_t button_id, uint8_t event, uint8_t action, uint8_t out3[3]);

/* ── QC Ultra Headphones 2 Codecs ───────────────────────────────────────── */

bmap_status_t bmap_parse_cnc(
    const uint8_t *payload,
    size_t len,
    uint8_t *out_current,
    uint8_t *out_max
);

bmap_status_t bmap_parse_eq(
    const uint8_t *payload,
    size_t len,
    bmap_eq_band_t out_bands[BMAP_MAX_EQ_BANDS],
    size_t *out_count
);
bmap_status_t bmap_build_eq_band(int8_t value, uint8_t band_id, uint8_t out2[2]);

bmap_status_t bmap_parse_multipoint(const uint8_t *payload, size_t len, bool *out_enabled);
bmap_status_t bmap_parse_bool(const uint8_t *payload, size_t len, bool *out_value);
void bmap_build_toggle(bool enabled, uint8_t out1[1]);

bmap_status_t bmap_parse_source(
    const uint8_t *payload,
    size_t len,
    bmap_source_info_t *out_info
);

bmap_status_t bmap_parse_audio_settings(
    const uint8_t *payload,
    size_t len,
    bmap_audio_settings_t *out_settings
);
bmap_status_t bmap_build_audio_settings(
    const bmap_audio_settings_t *settings,
    uint8_t out5[BMAP_AUDIO_SETTINGS_LEN]
);

/* Parses 48-byte STATUS payload (wind at [46], anc at [47]) or 40-byte SETGET echo. */
bmap_status_t bmap_parse_mode_config_48(
    const uint8_t *payload,
    size_t len,
    bmap_mode_config_t *out_cfg
);

/* Builds 40-byte ModeConfig SETGET payload. */
bmap_status_t bmap_build_mode_config_40(
    const bmap_mode_config_t *cfg,
    uint8_t out40[BMAP_MODE_CONFIG_40_LEN]
);

/* ── QC 35 / 35 II Codecs ───────────────────────────────────────────────── */

bmap_status_t bmap_parse_anr(const uint8_t *payload, size_t len, bmap_anr_t *out_anr);
bmap_status_t bmap_build_anr(bmap_anr_t anr, uint8_t out1[1]);

#ifdef __cplusplus
}
#endif

#endif /* BMAP_CODECS_H */
