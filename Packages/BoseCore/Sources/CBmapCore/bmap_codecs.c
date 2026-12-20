#include "bmap_codecs.h"
#include <string.h>

static bmap_status_t copy_cstr(const uint8_t *src, size_t src_len, char *out_str, size_t out_cap) {
    if (out_str == NULL || out_cap == 0) {
        return BMAP_STATUS_INVALID_ARG;
    }
    size_t copy_len = src_len;
    if (copy_len >= out_cap) {
        copy_len = out_cap - 1u;
    }
    if (copy_len > 0 && src != NULL) {
        memcpy(out_str, src, copy_len);
    }
    out_str[copy_len] = '\0';
    return BMAP_OK;
}

/* ── Shared Codecs ──────────────────────────────────────────────────────── */

bmap_status_t bmap_parse_battery(const uint8_t *payload, size_t len, uint8_t *out_percent) {
    if (payload == NULL || out_percent == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 1u) {
        return BMAP_STATUS_TRUNCATED;
    }
    /* Multi-cell earbuds (e.g. QC Ultra Earbuds 2) report 4-byte [level, _, _, component_id] records. */
    if (len >= 8u && (len % 4u) == 0u) {
        bool has_min_bud = false;
        uint8_t min_bud = 0u;
        bool has_first_valid = false;
        uint8_t first_valid = 0u;

        for (size_t i = 0u; i + 3u < len; i += 4u) {
            uint8_t level = payload[i];
            uint8_t comp = payload[i + 3u];
            if (level > 100u) {
                continue;
            }
            if (comp == 4u) {
                *out_percent = level;
                return BMAP_OK;
            }
            if (comp == 1u || comp == 2u) {
                if (!has_min_bud || level < min_bud) {
                    min_bud = level;
                    has_min_bud = true;
                }
            } else if (!has_first_valid) {
                first_valid = level;
                has_first_valid = true;
            }
        }
        if (has_min_bud) {
            *out_percent = min_bud;
            return BMAP_OK;
        }
        if (has_first_valid) {
            *out_percent = first_valid;
            return BMAP_OK;
        }
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    if (payload[0] > 100u) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    *out_percent = payload[0];
    return BMAP_OK;
}

bmap_status_t bmap_parse_firmware(
    const uint8_t *payload,
    size_t len,
    char *out_str,
    size_t out_cap
) {
    if (out_str == NULL || out_cap == 0) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len > 0 && payload == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    return copy_cstr(payload, len, out_str, out_cap);
}

bmap_status_t bmap_parse_product_name(
    const uint8_t *payload,
    size_t len,
    char *out_str,
    size_t out_cap
) {
    if (payload == NULL || out_str == NULL || out_cap == 0) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 1u) {
        return BMAP_STATUS_TRUNCATED;
    }
    return copy_cstr(payload + 1u, len - 1u, out_str, out_cap);
}

bmap_status_t bmap_build_product_name(
    const char *name,
    uint8_t *out_buf,
    size_t out_cap,
    size_t *out_len
) {
    if (name == NULL || out_buf == NULL || out_len == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    size_t len = strlen(name);
    if (len > BMAP_MAX_NAME_BYTES) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    if (out_cap < len) {
        return BMAP_STATUS_BUFFER_SMALL;
    }
    if (len > 0) {
        memcpy(out_buf, name, len);
    }
    *out_len = len;
    return BMAP_OK;
}

bmap_status_t bmap_parse_sidetone(const uint8_t *payload, size_t len, uint8_t *out_level) {
    if (payload == NULL || out_level == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 2u) {
        return BMAP_STATUS_TRUNCATED;
    }
    *out_level = payload[1];
    return BMAP_OK;
}

bmap_status_t bmap_build_sidetone(uint8_t level, uint8_t out2[2]) {
    if (out2 == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (level > (uint8_t)BMAP_SIDETONE_LOW) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    out2[0] = 0x01u; /* persist flag */
    out2[1] = level;
    return BMAP_OK;
}

bmap_status_t bmap_parse_voice_prompts(
    const uint8_t *payload,
    size_t len,
    bool *out_enabled,
    uint8_t *out_language_id
) {
    if (payload == NULL || out_enabled == NULL || out_language_id == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 1u) {
        return BMAP_STATUS_TRUNCATED;
    }
    *out_enabled = (((payload[0] >> 5u) & 0x01u) != 0u);
    *out_language_id = (uint8_t)(payload[0] & 0x1Fu);
    return BMAP_OK;
}

void bmap_build_voice_prompts(bool enabled, uint8_t language_id, uint8_t out1[1]) {
    if (out1 == NULL) {
        return;
    }
    out1[0] = (uint8_t)(((enabled ? 1u : 0u) << 5u) | (language_id & 0x1Fu));
}

bmap_status_t bmap_parse_buttons(
    const uint8_t *payload,
    size_t len,
    bmap_button_config_t *out_cfg
) {
    if (payload == NULL || out_cfg == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 3u) {
        return BMAP_STATUS_TRUNCATED;
    }

    out_cfg->button_id = payload[0];
    out_cfg->event = payload[1];
    out_cfg->action = payload[2];
    out_cfg->supported_mask = 0u;

    size_t mask_bytes = (len > 3u) ? (len - 3u) : 0u;
    if (mask_bytes > 4u) {
        mask_bytes = 4u;
    }
    for (size_t i = 0; i < mask_bytes; i++) {
        out_cfg->supported_mask |= ((uint32_t)payload[3u + i]) << (i * 8u);
    }
    return BMAP_OK;
}

void bmap_build_buttons(uint8_t button_id, uint8_t event, uint8_t action, uint8_t out3[3]) {
    if (out3 == NULL) {
        return;
    }
    out3[0] = button_id;
    out3[1] = event;
    out3[2] = action;
}

/* ── QC Ultra Headphones 2 Codecs ───────────────────────────────────────── */

bmap_status_t bmap_parse_cnc(
    const uint8_t *payload,
    size_t len,
    uint8_t *out_current,
    uint8_t *out_max
) {
    if (payload == NULL || out_current == NULL || out_max == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 3u) {
        return BMAP_STATUS_TRUNCATED;
    }
    *out_current = payload[1];
    *out_max = (payload[0] > 0u) ? (uint8_t)(payload[0] - 1u) : 0u;
    return BMAP_OK;
}

bmap_status_t bmap_parse_eq(
    const uint8_t *payload,
    size_t len,
    bmap_eq_band_t out_bands[BMAP_MAX_EQ_BANDS],
    size_t *out_count
) {
    if (payload == NULL || out_bands == NULL || out_count == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    size_t count = 0;
    for (size_t i = 0; i + 3u < len && count < BMAP_MAX_EQ_BANDS; i += 4u) {
        out_bands[count].min_val = (int8_t)payload[i];
        out_bands[count].max_val = (int8_t)payload[i + 1u];
        out_bands[count].current = (int8_t)payload[i + 2u];
        out_bands[count].band_id = payload[i + 3u];
        count += 1u;
    }
    *out_count = count;
    return (count > 0u) ? BMAP_OK : BMAP_STATUS_TRUNCATED;
}

bmap_status_t bmap_build_eq_band(int8_t value, uint8_t band_id, uint8_t out2[2]) {
    if (out2 == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (value < BMAP_EQ_MIN_VAL || value > BMAP_EQ_MAX_VAL) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    if (band_id >= BMAP_MAX_EQ_BANDS) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    out2[0] = (uint8_t)value;
    out2[1] = band_id;
    return BMAP_OK;
}

bmap_status_t bmap_parse_multipoint(const uint8_t *payload, size_t len, bool *out_enabled) {
    if (payload == NULL || out_enabled == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 1u) {
        return BMAP_STATUS_TRUNCATED;
    }
    *out_enabled = ((payload[0] & 0x01u) != 0u);
    return BMAP_OK;
}

bmap_status_t bmap_parse_bool(const uint8_t *payload, size_t len, bool *out_value) {
    if (payload == NULL || out_value == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 1u) {
        return BMAP_STATUS_TRUNCATED;
    }
    *out_value = (payload[0] != 0u);
    return BMAP_OK;
}

void bmap_build_toggle(bool enabled, uint8_t out1[1]) {
    if (out1 == NULL) {
        return;
    }
    out1[0] = enabled ? 1u : 0u;
}

bmap_status_t bmap_parse_source(
    const uint8_t *payload,
    size_t len,
    bmap_source_info_t *out_info
) {
    if (payload == NULL || out_info == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 3u) {
        return BMAP_STATUS_TRUNCATED;
    }

    memset(out_info, 0, sizeof(*out_info));
    out_info->type = (bmap_source_type_t)payload[2];
    if (out_info->type == BMAP_SOURCE_BLUETOOTH && len >= 9u) {
        out_info->has_mac = true;
        memcpy(out_info->mac, payload + 3u, 6u);
    }
    return BMAP_OK;
}

bmap_status_t bmap_parse_audio_settings(
    const uint8_t *payload,
    size_t len,
    bmap_audio_settings_t *out_settings
) {
    if (payload == NULL || out_settings == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < BMAP_AUDIO_SETTINGS_LEN) {
        return BMAP_STATUS_TRUNCATED;
    }

    out_settings->cnc_level  = payload[0];
    out_settings->auto_cnc   = (payload[1] != 0u);
    out_settings->spatial    = (bmap_spatial_t)payload[2];
    out_settings->wind_block = (payload[3] != 0u);
    out_settings->anc_toggle = (payload[4] != 0u);
    return BMAP_OK;
}

bmap_status_t bmap_build_audio_settings(
    const bmap_audio_settings_t *settings,
    uint8_t out5[BMAP_AUDIO_SETTINGS_LEN]
) {
    if (settings == NULL || out5 == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (settings->cnc_level > BMAP_CNC_MAX_VAL) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    if ((unsigned int)settings->spatial > (unsigned int)BMAP_SPATIAL_HEAD) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }

    out5[0] = settings->cnc_level;
    out5[1] = settings->auto_cnc ? 1u : 0u;
    out5[2] = (uint8_t)settings->spatial;
    out5[3] = settings->wind_block ? 1u : 0u;
    out5[4] = settings->anc_toggle ? 1u : 0u;
    return BMAP_OK;
}

bmap_status_t bmap_parse_mode_config_48(
    const uint8_t *payload,
    size_t len,
    bmap_mode_config_t *out_cfg
) {
    if (payload == NULL || out_cfg == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 6u) {
        return BMAP_STATUS_TRUNCATED;
    }

    memset(out_cfg, 0, sizeof(*out_cfg));
    out_cfg->mode_idx = payload[0];
    out_cfg->prompt_b1 = payload[1];
    out_cfg->prompt_b2 = payload[2];

    if (len >= BMAP_MODE_CONFIG_48_LEN) {
        /* 48-byte STATUS payload:
         * [3]=editable, [4]=configured, [6..37]=name, [42]=cnc, [43]=auto_cnc,
         * [44]=spatial, [45]=mirrors editable, [46]=wind_block, [47]=anc_toggle */
        out_cfg->editable   = (payload[3] != 0u);
        out_cfg->configured = (payload[4] != 0u);
        size_t name_len = strnlen((const char *)(payload + 6u), BMAP_MODE_NAME_SIZE);
        copy_cstr(payload + 6u, name_len, out_cfg->name, sizeof(out_cfg->name));
        out_cfg->cnc_level  = payload[42];
        out_cfg->auto_cnc   = (payload[43] != 0u);
        out_cfg->spatial    = (bmap_spatial_t)payload[44];
        out_cfg->wind_block = (payload[46] != 0u);
        out_cfg->anc_toggle = (payload[47] != 0u);
    } else if (len >= BMAP_MODE_CONFIG_40_LEN) {
        /* 40-byte SETGET echo payload (no flag bytes) */
        out_cfg->editable   = true;
        out_cfg->configured = true;
        size_t name_len = strnlen((const char *)(payload + 3u), BMAP_MODE_NAME_SIZE);
        copy_cstr(payload + 3u, name_len, out_cfg->name, sizeof(out_cfg->name));
        out_cfg->cnc_level  = payload[35];
        out_cfg->auto_cnc   = (payload[36] != 0u);
        out_cfg->spatial    = (bmap_spatial_t)payload[37];
        out_cfg->wind_block = (payload[38] != 0u);
        out_cfg->anc_toggle = (payload[39] != 0u);
    } else {
        size_t max_name = len - 3u;
        if (max_name > BMAP_MODE_NAME_SIZE) {
            max_name = BMAP_MODE_NAME_SIZE;
        }
        size_t name_len = strnlen((const char *)(payload + 3u), max_name);
        copy_cstr(payload + 3u, name_len, out_cfg->name, sizeof(out_cfg->name));
    }

    return BMAP_OK;
}

bmap_status_t bmap_build_mode_config_40(
    const bmap_mode_config_t *cfg,
    uint8_t out40[BMAP_MODE_CONFIG_40_LEN]
) {
    if (cfg == NULL || out40 == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (cfg->cnc_level > BMAP_CNC_MAX_VAL) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    if ((unsigned int)cfg->spatial > (unsigned int)BMAP_SPATIAL_HEAD) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }

    out40[0] = cfg->mode_idx;
    out40[1] = cfg->prompt_b1;
    out40[2] = cfg->prompt_b2;
    bmap_encode_mode_name(cfg->name, out40 + 3u);
    out40[35] = cfg->cnc_level;
    out40[36] = cfg->auto_cnc ? 1u : 0u;
    out40[37] = (uint8_t)cfg->spatial;
    out40[38] = cfg->wind_block ? 1u : 0u;
    out40[39] = cfg->anc_toggle ? 1u : 0u;
    return BMAP_OK;
}

/* ── QC 35 / 35 II Codecs ───────────────────────────────────────────────── */

bmap_status_t bmap_parse_anr(const uint8_t *payload, size_t len, bmap_anr_t *out_anr) {
    if (payload == NULL || out_anr == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < 1u) {
        return BMAP_STATUS_TRUNCATED;
    }
    if (payload[0] > (uint8_t)BMAP_ANR_LOW) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    *out_anr = (bmap_anr_t)payload[0];
    return BMAP_OK;
}

bmap_status_t bmap_build_anr(bmap_anr_t anr, uint8_t out1[1]) {
    if (out1 == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if ((unsigned int)anr > (unsigned int)BMAP_ANR_LOW) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }
    out1[0] = (uint8_t)anr;
    return BMAP_OK;
}
