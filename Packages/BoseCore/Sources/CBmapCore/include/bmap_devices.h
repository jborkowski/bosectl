#ifndef BMAP_DEVICES_H
#define BMAP_DEVICES_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define BMAP_VENDOR_ID_BOSE_BT  0x009Eu
#define BMAP_VENDOR_ID_BOSE_USB 0x05A7u
#define BMAP_VENDOR_ID_BOSE     BMAP_VENDOR_ID_BOSE_BT

static inline bool bmap_is_bose_vendor_id(uint16_t vendor_id) {
    return vendor_id == BMAP_VENDOR_ID_BOSE_BT || vendor_id == BMAP_VENDOR_ID_BOSE_USB;
}

/* Strictly scoped to Bose QC Ultra Headphones 2 / QC 2nd Gen / QC Ultra Earbuds 2
 * and Bose QC 35 / 35 II. */
typedef enum bmap_device_kind {
    BMAP_DEVICE_UNKNOWN   = 0,
    BMAP_DEVICE_QC_ULTRA2 = 1,
    BMAP_DEVICE_QC35      = 2
} bmap_device_kind_t;

typedef struct bmap_addr {
    uint8_t fblock;
    uint8_t func;
    bool    supported;
} bmap_addr_t;

typedef struct bmap_device_spec {
    bmap_device_kind_t kind;
    const char        *display_name;
    const char        *codename;
    uint8_t            rfcomm_channel;
    bool               has_init_packet;
    bmap_addr_t        init_addr;

    /* Shared addresses */
    bmap_addr_t battery;
    bmap_addr_t firmware;
    bmap_addr_t product_name;
    bmap_addr_t voice_prompts;
    bmap_addr_t buttons;
    bmap_addr_t sidetone;
    bmap_addr_t pairing;

    /* QC Ultra Headphones 2 addresses */
    bmap_addr_t cnc;
    bmap_addr_t eq;
    bmap_addr_t multipoint;
    bmap_addr_t auto_pause;
    bmap_addr_t auto_answer;
    bmap_addr_t routing;
    bmap_addr_t source;
    bmap_addr_t power;
    bmap_addr_t get_all_modes;
    bmap_addr_t current_mode;
    bmap_addr_t default_mode;
    bmap_addr_t mode_config;
    bmap_addr_t favorites;
    bmap_addr_t audio_settings;

    /* QC 35 / 35 II addresses */
    bmap_addr_t anr;

    /* Mode slot bounds (QC Ultra 2: presets 0..3, editable 4..10) */
    uint8_t preset_count;
    uint8_t editable_slot_first;
    uint8_t editable_slot_last;
} bmap_device_spec_t;

/* Maps a Bluetooth/USB product ID to a supported Bose device kind.
 * Returns BMAP_DEVICE_UNKNOWN for all unsupported models. */
bmap_device_kind_t bmap_lookup_product_id(uint16_t product_id);

/* Returns static device specification, or NULL if kind is unknown. */
const bmap_device_spec_t *bmap_get_device_spec(bmap_device_kind_t kind);

#ifdef __cplusplus
}
#endif

#endif /* BMAP_DEVICES_H */
