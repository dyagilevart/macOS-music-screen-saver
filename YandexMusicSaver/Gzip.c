#include <stdlib.h>
#include <string.h>
#include <zlib.h>

/* Inflates a gzip member. Returns a malloc'd buffer the caller frees, or NULL. */
void *yms_gunzip(const void *src, int src_len, int *out_len) {
    if (out_len) *out_len = 0;
    if (!src || src_len < 18 || !out_len) return NULL;

    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    /* 16 + MAX_WBITS: gzip wrapper, then raw inflate. */
    if (inflateInit2(&stream, 16 + MAX_WBITS) != Z_OK) return NULL;

    size_t capacity = (size_t)src_len * 6;
    if (capacity < 65536) capacity = 65536;
    if (capacity > 32 * 1024 * 1024) capacity = 32 * 1024 * 1024;
    unsigned char *buffer = malloc(capacity);
    if (!buffer) {
        inflateEnd(&stream);
        return NULL;
    }

    stream.next_in = (Bytef *)src;
    stream.avail_in = (uInt)src_len;
    stream.next_out = buffer;
    stream.avail_out = (uInt)capacity;

    int status;
    while ((status = inflate(&stream, Z_NO_FLUSH)) != Z_STREAM_END) {
        if (status != Z_OK) {
            inflateEnd(&stream);
            free(buffer);
            return NULL;
        }
        if (stream.avail_out == 0) {
            size_t used = capacity;
            if (capacity > 32 * 1024 * 1024) {
                inflateEnd(&stream);
                free(buffer);
                return NULL;
            }
            capacity *= 2;
            unsigned char *grown = realloc(buffer, capacity);
            if (!grown) {
                inflateEnd(&stream);
                free(buffer);
                return NULL;
            }
            buffer = grown;
            stream.next_out = buffer + used;
            stream.avail_out = (uInt)(capacity - used);
        }
    }

    *out_len = (int)stream.total_out;
    inflateEnd(&stream);
    return buffer;
}
