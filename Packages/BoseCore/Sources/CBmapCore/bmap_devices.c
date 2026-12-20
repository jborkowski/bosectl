#include "bmap_devices.h"
#include <stddef.h>

#define BMAP_SHARED_SPECS \
    .battery             = {2u, 2u, true}, \
    .firmware            = {0u, 5u, true}, \
    .product_name        = {1u, 2u, true}, \
    .voice_prompts       = {1u, 3u, true}, \
    .buttons             = {1u, 9u, true}, \
    .sidetone            = {1u, 11u, true}, \
    .pairing             = {4u, 8u, true},

static const bmap_device_spec_t SPEC_QC_ULTRA2 = {
    .kind                = BMAP_DEVICE_QC_ULTRA2,
    .display_name        = "Bose QC Ultra Headphones 2",
    .codename            = "wolverine",
    .rfcomm_channel      = 2u,
    .has_init_packet     = false,
    .init_addr           = {0u, 0u, false},

    BMAP_SHARED_SPECS

    .cnc                 = {1u, 5u, true},
    .eq                  = {1u, 7u, true},
    .multipoint          = {1u, 10u, true},
    .auto_pause          = {1u, 24u, true},
    .auto_answer         = {1u, 27u, true},
    .routing             = {4u, 12u, true},
    .source              = {5u, 1u, true},
    .power               = {7u, 4u, true},
    .get_all_modes       = {31u, 1u, true},
    .current_mode        = {31u, 3u, true},
    .default_mode        = {31u, 4u, true},
    .mode_config         = {31u, 6u, true},
    .favorites           = {31u, 8u, true},
    .audio_settings      = {31u, 10u, true},

    .anr                 = {0u, 0u, false},

    .preset_count        = 4u,
    .editable_slot_first = 4u,
    .editable_slot_last  = 10u
};

static const bmap_device_spec_t SPEC_QC35 = {
    .kind                = BMAP_DEVICE_QC35,
    .display_name        = "Bose QuietComfort 35",
    .codename            = "baywolf",
    .rfcomm_channel      = 8u,
    .has_init_packet     = true,
    .init_addr           = {0u, 1u, true},

    BMAP_SHARED_SPECS

    .cnc                 = {0u, 0u, false},
    .eq                  = {0u, 0u, false},
    .multipoint          = {0u, 0u, false},
    .auto_pause          = {0u, 0u, false},
    .auto_answer         = {0u, 0u, false},
    .routing             = {0u, 0u, false},
    .source              = {0u, 0u, false},
    .power               = {0u, 0u, false},
    .get_all_modes       = {0u, 0u, false},
    .current_mode        = {0u, 0u, false},
    .default_mode        = {0u, 0u, false},
    .mode_config         = {0u, 0u, false},
    .favorites           = {0u, 0u, false},
    .audio_settings      = {0u, 0u, false},

    .anr                 = {1u, 6u, true},

    .preset_count        = 0u,
    .editable_slot_first = 0u,
    .editable_slot_last  = 0u
};

bmap_device_kind_t bmap_lookup_product_id(uint16_t product_id) {
    switch (product_id) {
        case 0x4062u: /* QC Ultra Earbuds (2nd Gen), edith */
        case 0x4082u: /* QC Ultra Headphones (2nd Gen), wolverine */
        case 0x4083u: /* QC Headphones (2nd Gen), same protocol layout */
            return BMAP_DEVICE_QC_ULTRA2;
        case 0x400Cu: /* QC 35, wolfcastle */
        case 0x4020u: /* QC 35 II, baywolf */
            return BMAP_DEVICE_QC35;
        default:
            return BMAP_DEVICE_UNKNOWN;
    }
}

const bmap_device_spec_t *bmap_get_device_spec(bmap_device_kind_t kind) {
    switch (kind) {
        case BMAP_DEVICE_QC_ULTRA2: return &SPEC_QC_ULTRA2;
        case BMAP_DEVICE_QC35:      return &SPEC_QC35;
        case BMAP_DEVICE_UNKNOWN:
        default:                    return NULL;
    }
}
