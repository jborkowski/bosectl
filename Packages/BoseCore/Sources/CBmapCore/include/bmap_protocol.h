#ifndef BMAP_PROTOCOL_H
#define BMAP_PROTOCOL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define BMAP_HEADER_SIZE      4u
#define BMAP_MAX_PAYLOAD_SIZE 255u
#define BMAP_MODE_NAME_SIZE   32u

/* BMAP operator codes carried in the low nibble of the flags byte. */
typedef enum bmap_op {
    BMAP_OP_SET        = 0,
    BMAP_OP_GET        = 1,
    BMAP_OP_SETGET     = 2,
    BMAP_OP_STATUS     = 3,
    BMAP_OP_ERROR      = 4,
    BMAP_OP_START      = 5,
    BMAP_OP_RESULT     = 6,
    BMAP_OP_PROCESSING = 7
} bmap_op_t;

/* BMAP error codes returned in payload[0] of ERROR responses. */
typedef enum bmap_err_code {
    BMAP_ERR_UNKNOWN            = 0,
    BMAP_ERR_LENGTH             = 1,
    BMAP_ERR_CHKSUM             = 2,
    BMAP_ERR_FBLOCK_NOT_SUPP    = 3,
    BMAP_ERR_FUNC_NOT_SUPP      = 4,
    BMAP_ERR_OP_NOT_SUPP_AUTH   = 5,
    BMAP_ERR_INVALID_DATA       = 6,
    BMAP_ERR_DATA_UNAVAIL       = 7,
    BMAP_ERR_RUNTIME            = 8,
    BMAP_ERR_TIMEOUT            = 9,
    BMAP_ERR_INVALID_STATE      = 10,
    BMAP_ERR_INVALID_TRANSITION = 15,
    BMAP_ERR_INSECURE_TRANSPORT = 20
} bmap_err_code_t;

typedef enum bmap_status {
    BMAP_OK                  = 0,
    BMAP_STATUS_INVALID_ARG  = -1,
    BMAP_STATUS_BUFFER_SMALL = -2,
    BMAP_STATUS_TRUNCATED    = -3,
    BMAP_STATUS_BAD_OPERATOR = -4,
    BMAP_STATUS_OUT_OF_RANGE = -5
} bmap_status_t;

typedef struct bmap_frame {
    uint8_t   fblock;
    uint8_t   func;
    bmap_op_t op;
    uint8_t   payload_len;
    uint8_t   payload[BMAP_MAX_PAYLOAD_SIZE];
} bmap_frame_t;

const char *bmap_op_name(bmap_op_t op);
const char *bmap_error_name(uint8_t code);

bmap_status_t bmap_encode_packet(
    uint8_t fblock,
    uint8_t func,
    bmap_op_t op,
    const uint8_t *payload,
    size_t payload_len,
    uint8_t *out_buf,
    size_t out_cap,
    size_t *out_len
);

bmap_status_t bmap_parse_frame(
    const uint8_t *buf,
    size_t len,
    bmap_frame_t *out_frame,
    size_t *bytes_consumed
);

bmap_status_t bmap_parse_all(
    const uint8_t *buf,
    size_t len,
    bmap_frame_t *out_frames,
    size_t max_frames,
    size_t *out_count
);

void bmap_encode_mode_name(const char *utf8_str, uint8_t out32[BMAP_MODE_NAME_SIZE]);

#ifdef __cplusplus
}
#endif

#endif /* BMAP_PROTOCOL_H */
