package com.csqtt.client

import java.util.Locale

private val domainPattern = Regex("^[a-z0-9\u0400-\u04ff]([a-z0-9\u0400-\u04ff\\-]{0,61}[a-z0-9\u0400-\u04ff])?$")
private val packagePattern = Regex("^[a-zA-Z][a-zA-Z0-9_]*(\\.[a-zA-Z0-9_]+)+$")

internal fun cleanDomain(raw: String): String {
    val trimmed = raw.trim().lowercase()
        .removePrefix("https://")
        .removePrefix("http://")
        .removePrefix("www.")
        .substringBefore('/')
        .substringBefore(':')
        .substringBefore('?')
        .substringBefore('#')
    return trimmed.trim(',', ';', ' ', '\t', '\n', '\r', '.', '(', ')', '[', ']', '"', '\'')
}

internal fun isValidDomain(domain: String): Boolean {
    if (domain.length < 3 || domain.length > 253) return false
    val parts = domain.split('.')
    if (parts.size < 2) return false
    val tld = parts.last()
    if (tld.length < 2 || !tld.any { it.isLetter() }) return false
    return parts.all { domainPattern.matches(it) }
}

internal fun parseDomainsFromText(text: String): List<String> {
    return text.split(Regex("[,;\\s\\n\\r]+"))
        .map { cleanDomain(it) }
        .filter { isValidDomain(it) }
        .distinct()
        .take(1024)
}

internal fun isValidIpv4(ip: String): Boolean {
    val parts = ip.split('.')
    if (parts.size != 4) return false
    return parts.all { part ->
        val num = part.toIntOrNull() ?: return false
        num in 0..255 && (part == "0" || !part.startsWith("0"))
    }
}

internal fun isValidIpRule(raw: String): Boolean {
    val item = raw.trim()
    if (item.isEmpty()) return false
    if (item.contains('/')) {
        val parts = item.split('/')
        if (parts.size != 2) return false
        val prefix = parts[1].toIntOrNull() ?: return false
        return prefix in 0..32 && isValidIpv4(parts[0].trim())
    }
    if (item.contains('-')) {
        val parts = item.split('-')
        if (parts.size != 2) return false
        return isValidIpv4(parts[0].trim()) && isValidIpv4(parts[1].trim())
    }
    return isValidIpv4(item)
}

internal fun cleanIpRule(raw: String): String {
    val item = raw.trim()
    if (item.contains('-')) {
        val parts = item.split('-')
        if (parts.size == 2) {
            return "${parts[0].trim()}-${parts[1].trim()}"
        }
    }
    return item
}

internal fun parseIpsFromText(text: String): List<String> {
    return text.split(Regex("[,;\\s\\n\\r]+"))
        .map { cleanIpRule(it) }
        .filter { isValidIpRule(it) }
        .distinct()
        .take(1024)
}

internal fun isValidPackage(pkg: String): Boolean {
    if (pkg.length < 3 || pkg.length > 255) return false
    val parts = pkg.split('.')
    if (parts.size < 2) return false
    return packagePattern.matches(pkg)
}

internal fun parseAppExportFromText(text: String): Pair<Set<String>, Set<String>>? {
    val lines = text.lines()
    var currentSection: String? = null
    val black = mutableSetOf<String>()
    val white = mutableSetOf<String>()
    var headerFound = false

    fun extractPkgs(line: String): List<String> {
        val clean = line.substringBefore('#').substringBefore("//").trim()
        if (clean.isBlank()) return emptyList()
        return clean.split(Regex("[,;\\s\\t]+"))
            .map { it.trim().trim(',', ';', '"', '\'').substringBefore(':').substringBefore('=').trim() }
            .filter { isValidPackage(it) }
    }

    for (line in lines) {
        val trimmed = line.trim()
        if (trimmed.isEmpty()) continue
        val lower = trimmed.lowercase()
        if (lower.startsWith("чёрный-список:") || lower.startsWith("черный-список:") ||
            lower.startsWith("чёрный список:") || lower.startsWith("черный список:") ||
            lower.startsWith("blacklist:") || lower.startsWith("black:")
        ) {
            headerFound = true
            currentSection = "black"
            val rest = trimmed.substringAfter(':').trim()
            if (rest.isNotEmpty()) black.addAll(extractPkgs(rest))
        } else if (lower.startsWith("белый-список:") || lower.startsWith("белый список:") ||
            lower.startsWith("whitelist:") || lower.startsWith("white:")
        ) {
            headerFound = true
            currentSection = "white"
            val rest = trimmed.substringAfter(':').trim()
            if (rest.isNotEmpty()) white.addAll(extractPkgs(rest))
        } else {
            if (currentSection == "black") {
                black.addAll(extractPkgs(trimmed))
            } else if (currentSection == "white") {
                white.addAll(extractPkgs(trimmed))
            }
        }
    }
    return if (headerFound) Pair(black, white) else null
}
