package local.mando

import java.net.URI
import java.net.URLDecoder

/** Lo que trae el QR del computador: `mando://pair?n=<nombre>&h=<ip>,<ip>&c=<código>&o=<sistema>`. */
data class Pairing(val raw: String, val name: String, val hosts: List<String>, val code: String, val desktop: Desktop) {
    companion object {
        /** `null` si el texto no es un QR de Mando. */
        fun parse(raw: String): Pairing? {
            val uri = runCatching { URI(raw) }.getOrNull() ?: return null
            if (uri.scheme != "mando" || uri.host != "pair") return null
            val query = uri.rawQuery.orEmpty().split('&').associate {
                it.substringBefore('=') to URLDecoder.decode(it.substringAfter('=', ""), "UTF-8")
            }
            val code = query["c"]?.takeIf { it.isNotEmpty() } ?: return null
            val desktop = Desktop.fromQr(query["o"]) ?: return null
            return Pairing(raw, query["n"].orEmpty(), query["h"].orEmpty().split(',').filter { it.isNotEmpty() }, code, desktop)
        }
    }
}
