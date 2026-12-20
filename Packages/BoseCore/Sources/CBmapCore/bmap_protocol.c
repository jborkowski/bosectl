#include "bmap_protocol.h"
#include <string.h>

const char *bmap_op_name(bmap_op_t op) {
    switch (op) {
        case BMAP_OP_SET:        return "SET";
        case BMAP_OP_GET:        return "GET";
        case BMAP_OP_SETGET:     return "SETGET";
        case BMAP_OP_STATUS:     return "STATUS";
        case BMAP_OP_ERROR:      return "ERROR";
        case BMAP_OP_START:      return "START";
        case BMAP_OP_RESULT:     return "RESULT";
        case BMAP_OP_PROCESSING: return "PROCESSING";
    }
    return "UNKNOWN";
}

const char *bmap_error_name(uint8_t code) {
    switch (code) {
        case BMAP_ERR_UNKNOWN:            return "Unknown";
        case BMAP_ERR_LENGTH:             return "Length";
        case BMAP_ERR_CHKSUM:             return "Chksum";
        case BMAP_ERR_FBLOCK_NOT_SUPP:    return "FblockNotSupp";
        case BMAP_ERR_FUNC_NOT_SUPP:      return "FuncNotSupp";
        case BMAP_ERR_OP_NOT_SUPP_AUTH:   return "OpNotSupp(auth)";
        case BMAP_ERR_INVALID_DATA:       return "InvalidData";
        case BMAP_ERR_DATA_UNAVAIL:       return "DataUnavail";
        case BMAP_ERR_RUNTIME:            return "Runtime";
        case BMAP_ERR_TIMEOUT:            return "Timeout";
        case BMAP_ERR_INVALID_STATE:      return "InvalidState";
        case BMAP_ERR_INVALID_TRANSITION: return "InvalidTransition";
        case BMAP_ERR_INSECURE_TRANSPORT: return "InsecureTransport";
        default:                          return "Unknown";
    }
}

bmap_status_t bmap_encode_packet(
    uint8_t fblock,
    uint8_t func,
    bmap_op_t op,
    const uint8_t *payload,
    size_t payload_len,
    uint8_t *out_buf,
    size_t out_cap,
    size_t *out_len
) {
    if (out_buf == NULL || out_len == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (payload_len > 0 && payload == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if ((unsigned int)op > (unsigned int)BMAP_OP_PROCESSING) {
        return BMAP_STATUS_BAD_OPERATOR;
    }
    if (payload_len > BMAP_MAX_PAYLOAD_SIZE) {
        return BMAP_STATUS_OUT_OF_RANGE;
    }

    size_t total = BMAP_HEADER_SIZE + payload_len;
    if (out_cap < total) {
        return BMAP_STATUS_BUFFER_SMALL;
    }

    out_buf[0] = fblock;
    out_buf[1] = func;
    out_buf[2] = (uint8_t)((unsigned int)op & 0x0Fu);
    out_buf[3] = (uint8_t)payload_len;
    if (payload_len > 0) {
        memcpy(out_buf + BMAP_HEADER_SIZE, payload, payload_len);
    }
    *out_len = total;
    return BMAP_OK;
}

bmap_status_t bmap_parse_frame(
    const uint8_t *buf,
    size_t len,
    bmap_frame_t *out_frame,
    size_t *bytes_consumed
) {
    if (buf == NULL || out_frame == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    if (len < BMAP_HEADER_SIZE) {
        return BMAP_STATUS_TRUNCATED;
    }

    uint8_t raw_op = (uint8_t)(buf[2] & 0x0Fu);
    if (raw_op > (uint8_t)BMAP_OP_PROCESSING) {
        return BMAP_STATUS_BAD_OPERATOR;
    }

    uint8_t payload_len = buf[3];
    size_t total = BMAP_HEADER_SIZE + (size_t)payload_len;
    if (len < total) {
        return BMAP_STATUS_TRUNCATED;
    }

    out_frame->fblock = buf[0];
    out_frame->func = buf[1];
    out_frame->op = (bmap_op_t)raw_op;
    out_frame->payload_len = payload_len;
    memset(out_frame->payload, 0, sizeof(out_frame->payload));
    if (payload_len > 0) {
        memcpy(out_frame->payload, buf + BMAP_HEADER_SIZE, payload_len);
    }

    if (bytes_consumed != NULL) {
        *bytes_consumed = total;
    }
    return BMAP_OK;
}

bmap_status_t bmap_parse_all(
    const uint8_t *buf,
    size_t len,
    bmap_frame_t *out_frames,
    size_t max_frames,
    size_t *out_count
) {
    if (out_count == NULL) {
        return BMAP_STATUS_INVALID_ARG;
    }
    *out_count = 0;

    if (len == 0) {
        return BMAP_OK;
    }
    if (buf == NULL || (max_frames > 0 && out_frames == NULL)) {
        return BMAP_STATUS_INVALID_ARG;
    }

    size_t pos = 0;
    size_t count = 0;
    while (pos < len && count < max_frames) {
        size_t consumed = 0;
        bmap_status_t st = bmap_parse_frame(buf + pos, len - pos, &out_frames[count], &consumed);
        if (st != BMAP_OK) {
            break;
        }
        pos += consumed;
        count += 1;
    }

    *out_count = count;
    return BMAP_OK;
}

void bmap_encode_mode_name(const char *utf8_str, uint8_t out32[BMAP_MODE_NAME_SIZE]) {
    if (out32 == NULL) {
        return;
    }
    memset(out32, 0, BMAP_MODE_NAME_SIZE);
    if (utf8_str == NULL) {
        return;
    }

    size_t len = strlen(utf8_str);
    if (len > BMAP_MODE_NAME_SIZE - 1u) {
        len = BMAP_MODE_NAME_SIZE - 1u;
    }
    if (len > 0) {
        memcpy(out32, utf8_str, len);
    }
    out32[len] = 0u;
}
