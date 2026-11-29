#include "packet.h"
#include <math.h>
#include <string.h>

void sealer_init(Sealer *s, const char *code) {
    g_autofree char *seed = g_strconcat("mando:", code, NULL);
    gsize n = sizeof s->key;
    GChecksum *sha = g_checksum_new(G_CHECKSUM_SHA256);
    g_checksum_update(sha, (const guchar *)seed, -1);
    g_checksum_get_digest(sha, s->key, &n);
    g_checksum_free(sha);
    s->last_seq = 0;
}

static void tag(const Sealer *s, const guint8 *body, gsize len, guint8 out[MANDO_TAG_LEN]) {
    guint8 digest[32];
    gsize n = sizeof digest;
    GHmac *hmac = g_hmac_new(G_CHECKSUM_SHA256, s->key, sizeof s->key);
    g_hmac_update(hmac, body, len);
    g_hmac_get_digest(hmac, digest, &n);
    g_hmac_unref(hmac);
    memcpy(out, digest, MANDO_TAG_LEN);
}

gboolean sealer_open(Sealer *s, const guint8 *data, gsize len, guint64 now, Packet *out) {
    if (len < MANDO_HEADER_LEN + MANDO_TAG_LEN) return FALSE;
    gsize body = len - MANDO_TAG_LEN;
    guint8 expected[MANDO_TAG_LEN], diff = 0;
    tag(s, data, body, expected);
    for (int i = 0; i < MANDO_TAG_LEN; i++) diff |= expected[i] ^ data[body + i]; /* tiempo constante */
    if (diff) return FALSE;
    guint64 seq = 0;
    for (int i = 0; i < 8; i++) seq = seq << 8 | data[i];
    if (seq <= s->last_seq || (seq > now ? seq - now : now - seq) >= (guint64)MANDO_MAX_SKEW_US) return FALSE;
    s->last_seq = seq;
    *out = (Packet){seq, data[8], data + MANDO_HEADER_LEN, body - MANDO_HEADER_LEN};
    return TRUE;
}

gsize sealer_seal(const Sealer *s, guint64 seq, guint8 type, const guint8 *payload, gsize len, guint8 *out) {
    for (int i = 0; i < 8; i++) out[i] = seq >> (56 - 8 * i);
    out[8] = type;
    if (len) memcpy(out + MANDO_HEADER_LEN, payload, len);
    tag(s, out, MANDO_HEADER_LEN + len, out + MANDO_HEADER_LEN + len);
    return MANDO_HEADER_LEN + len + MANDO_TAG_LEN;
}

float packet_f32(const Packet *p, gsize at) {
    if (p->len < at + 4) return 0;
    guint32 bits = (guint32)p->payload[at] << 24 | p->payload[at + 1] << 16 | p->payload[at + 2] << 8 | p->payload[at + 3];
    float f;
    memcpy(&f, &bits, sizeof f);
    /* Pasar NaN o un float enorme a int es comportamiento indefinido: todos los floats entran por aquí. */
    if (!isfinite(f)) return 0;
    return f > MANDO_MAX_F32 ? MANDO_MAX_F32 : f < -MANDO_MAX_F32 ? -MANDO_MAX_F32 : f;
}
