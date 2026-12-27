package com.tomadoi.app.sardry

import android.content.Context
import android.os.Build
import android.os.Process
import android.util.Log
import java.io.File
import java.io.FileOutputStream
import java.io.PrintWriter
import java.io.StringWriter
import java.nio.file.Files
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean

private const val CRASH_LOG_TAG = "SardryCrashLog"
private const val MAX_CRASH_LOG_FILES = 20
private const val REDACTED = "[REDACTED]"
private const val SECRET_KEY_PATTERN =
    "access_?token|refresh_?token|id_?token|login_?token|auth_?token|" +
        "session_?token|client_?secret|api_?token|api_?key|secret_?key|" +
        "access_?key|signing_?key|recovery_?key|private_?key|code_?verifier|" +
        "session_?key|key_?material|passphrase|passcode|passwd|password|" +
        "authorization|set-cookie|cookie|" +
        "x[-_](?:api[-_]?key|api[-_]?token|auth[-_]?token|access[-_]?token|" +
        "session[-_]?token|matrix[-_]?access[-_]?token|csrf[-_]?token|" +
        "refresh[-_]?token|id[-_]?token|secret[-_]?key|signing[-_]?key)|" +
        "secret|jwt|token"

private val pemPrivateKeyRegex = Regex(
    """-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----""",
    RegexOption.IGNORE_CASE,
)
private val pemPrivateKeyTruncatedRegex = Regex(
    """-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*""",
    RegexOption.IGNORE_CASE,
)
private val urlCredentialsRegex =
    Regex("""\b([A-Za-z][A-Za-z0-9+.-]*://)([^/\s:@]+):([^/\s@]+)@""")
private val urlTokenUserinfoRegex =
    Regex("""\b([A-Za-z][A-Za-z0-9+.-]*://)([^/\s@:]+)@""")
private val authHeaderRegex = Regex(
    """\b(Proxy-Authorization|Authorization)[ \t]*:[ \t]*(?:(?!(?:"|'))(?:(Bearer|Basic)[ \t]+(?:\[REDACTED\]|[^\r\n,;"'}\]]+))|(?!(?:"|'))(?!(?:Bearer|Basic)\b)(?:[A-Za-z][A-Za-z0-9_-]*[ \t]+)?(\[REDACTED\]|[^\r\n}\]]+))""",
    RegexOption.IGNORE_CASE,
)
private val cookieHeaderRegex = Regex(
    """\b(Set-Cookie|Cookie)[ \t]*:[ \t]*[^\r\n]+""",
    RegexOption.IGNORE_CASE,
)
private val secretHeaderRegex = Regex(
    """\b(X-(?:[A-Za-z0-9]+-)*(?:Token|Key|Secret))[ \t]*:[ \t]*(\[REDACTED\]|[^\r\n}\]]+)""",
    RegexOption.IGNORE_CASE,
)
private val queryParamRegex = Regex(
    """([?&#](?:access_?token|refresh_?token|id_?token|login_?token|loginToken|auth_?token|session_?token|client_?secret|recovery_?key|private_?key|code_?verifier|session_?key|key_?material|passphrase|passcode|passwd|password|secret_?key|api_?key|api_?token|access_?key|signing_?key|secret|jwt|token|code)=)([^&\s#]+)""",
    RegexOption.IGNORE_CASE,
)
private val jwtRegex =
    Regex("""eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}""")
private val matrixTokenRegex =
    Regex("""\b(?:syt|syr|syg|mat|mar|mda|mct)_[A-Za-z0-9._~+/=%-]+""")
private val bearerStandaloneRegex = Regex(
    """Bearer[ \t]+(?:\[REDACTED\]|[^\s,;"'}\]]+)""",
    RegexOption.IGNORE_CASE,
)
private val matrixRecoveryKeyRegex = Regex(
    """\bEs[1-9A-HJ-NP-Za-km-z]{2}(?:\s+[1-9A-HJ-NP-Za-km-z]{4}){11}\b|\bEs[1-9A-HJ-NP-Za-km-z]{46}\b""",
)
private val jsonDoubleQuotedRegex = Regex(
    "\"($SECRET_KEY_PATTERN)\"(\\s*[:=]\\s*)\"(?:\\\\.|[^\"\\\\])*\"",
    RegexOption.IGNORE_CASE,
)
private val jsonSingleQuotedRegex = Regex(
    """'($SECRET_KEY_PATTERN)'(\s*[:=]\s*)'(?:\\.|[^'\\])*'""",
    RegexOption.IGNORE_CASE,
)
private val quotedKeyUnquotedValueRegex = Regex(
    """(["'])($SECRET_KEY_PATTERN)\1(\s*[:=]\s*)(?!(?:["']))(\[REDACTED\]|\[[^\[\]]*\]|\{[^{}]*\}|[^,\s}\]]+)""",
    RegexOption.IGNORE_CASE,
)
private val unquotedSecretPairRegex = Regex(
    """(?<![A-Za-z0-9_-])($SECRET_KEY_PATTERN)(?![A-Za-z0-9_-])(\s*[:=]\s*)(?!(?:(?:Bearer|Basic)\s+\[REDACTED\]))(\[REDACTED\]|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\[[^\[\]]*\]|\{[^{}]*\}|[^\s,;}\]]+)""",
    RegexOption.IGNORE_CASE,
)
private val crashLogFileNameRegex = Regex(
    """^crash_(\d{8})_(\d{6})_(\d{3})_([a-z]+)(?:_(\d+))?\.log$""",
)

/** トークン・JWT・認証ヘッダ・Cookie・パスワード・リカバリーキー・PEM 秘密鍵をマスクする。 */
fun sanitizeCrashLogText(text: String): String {
    if (text.isEmpty()) return text
    var out = text
    out = pemPrivateKeyRegex.replace(out, REDACTED)
    out = pemPrivateKeyTruncatedRegex.replace(out, REDACTED)
    out = urlCredentialsRegex.replace(out) { m ->
        "${m.groupValues[1]}$REDACTED@"
    }
    out = urlTokenUserinfoRegex.replace(out) { m ->
        "${m.groupValues[1]}$REDACTED@"
    }
    out = authHeaderRegex.replace(out) { m ->
        val name = m.groupValues[1]
        val bearerOrBasic = m.groupValues[2]
        if (bearerOrBasic.isNotEmpty()) {
            "$name: $bearerOrBasic $REDACTED"
        } else {
            "$name: $REDACTED"
        }
    }
    out = cookieHeaderRegex.replace(out) { m -> "${m.groupValues[1]}: $REDACTED" }
    out = secretHeaderRegex.replace(out) { m -> "${m.groupValues[1]}: $REDACTED" }
    out = queryParamRegex.replace(out) { m -> "${m.groupValues[1]}$REDACTED" }
    out = jwtRegex.replace(out, REDACTED)
    out = matrixTokenRegex.replace(out, REDACTED)
    out = bearerStandaloneRegex.replace(out, "Bearer $REDACTED")
    out = matrixRecoveryKeyRegex.replace(out, REDACTED)
    out = jsonDoubleQuotedRegex.replace(out) { m ->
        "\"${m.groupValues[1]}\"${m.groupValues[2]}\"$REDACTED\""
    }
    out = jsonSingleQuotedRegex.replace(out) { m ->
        "'${m.groupValues[1]}'${m.groupValues[2]}'$REDACTED'"
    }
    out = quotedKeyUnquotedValueRegex.replace(out) { m ->
        val value = m.groupValues[4]
        if (value == REDACTED) {
            m.value
        } else {
            val quote = m.groupValues[1]
            "$quote${m.groupValues[2]}$quote${m.groupValues[3]}$REDACTED"
        }
    }
    out = unquotedSecretPairRegex.replace(out) { m ->
        val value = m.groupValues[3]
        if (value == REDACTED) {
            m.value
        } else if (value.length >= 2 &&
            ((value.startsWith("\"") && value.endsWith("\"")) ||
                (value.startsWith("'") && value.endsWith("'")))
        ) {
            val quote = value.substring(0, 1)
            "${m.groupValues[1]}${m.groupValues[2]}$quote$REDACTED$quote"
        } else {
            "${m.groupValues[1]}${m.groupValues[2]}$REDACTED"
        }
    }
    return out
}

object CrashLogHandler : Thread.UncaughtExceptionHandler {
    private val lock = Any()
    private val enabled = AtomicBoolean(false)
    private val writing = AtomicBoolean(false)

    @Volatile
    private var directory: File? = null

    @Volatile
    private var appInfo: String = ""

    @Volatile
    private var originalHandler: Thread.UncaughtExceptionHandler? = null

    @Volatile
    private var installed = false

    fun install(context: Context) {
        synchronized(lock) {
            if (installed) return
            installed = true
            val dir = File(context.filesDir, "crash_logs")
            directory = dir
            enabled.set(File(dir, ".enabled").exists())
            originalHandler = Thread.getDefaultUncaughtExceptionHandler()
            Thread.setDefaultUncaughtExceptionHandler(this)
        }
    }

    fun configure(enabled: Boolean, directoryPath: String?, appInfo: String?) {
        synchronized(lock) {
            val dir = if (!directoryPath.isNullOrBlank()) File(directoryPath) else directory
            directory = dir
            this.appInfo = appInfo ?: ""
            this.enabled.set(enabled)
            if (dir != null) {
                val marker = File(dir, ".enabled")
                try {
                    if (enabled) {
                        dir.mkdirs()
                        if (!marker.exists()) marker.writeText("1")
                    } else if (marker.exists()) {
                        marker.delete()
                    }
                } catch (e: Exception) {
                    Log.w(CRASH_LOG_TAG, "failed to update marker", e)
                }
            }
        }
    }

    override fun uncaughtException(thread: Thread, throwable: Throwable) {
        if (enabled.get() && writing.compareAndSet(false, true)) {
            try {
                writeReport(thread, throwable)
            } catch (t: Throwable) {
                try {
                    Log.w(CRASH_LOG_TAG, "failed to write crash log", t)
                } catch (_: Throwable) {
                }
            } finally {
                writing.set(false)
            }
        }
        val original = originalHandler
        if (original != null && original !== this) {
            original.uncaughtException(thread, throwable)
        }
    }

    private fun buildReport(thread: Thread, throwable: Throwable, now: Date): String {
        val utc = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(now)
        val local = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSSXXX", Locale.US).format(now)
        val writer = StringWriter()
        throwable.printStackTrace(PrintWriter(writer))
        return buildString {
            appendLine("Sardry Crash Report (Android native)")
            appendLine("Time (UTC): $utc")
            appendLine("Time (Local): $local")
            appendLine("Source: android")
            appendLine("AppInfo: $appInfo")
            appendLine(
                "OS: Android ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT}) " +
                    "${Build.MANUFACTURER} ${Build.MODEL}",
            )
            appendLine("PID: ${Process.myPid()}")
            appendLine("Thread: ${thread.name}")
            appendLine("Error:")
            appendLine(writer.toString())
        }
    }

    private fun writeReport(thread: Thread, throwable: Throwable) {
        val dir = directory ?: return
        try {
            if (!dir.exists()) dir.mkdirs()
        } catch (e: Exception) {
            Log.w(CRASH_LOG_TAG, "failed to create crash log directory", e)
        }
        try {
            val marker = File(dir, ".enabled")
            if (!marker.exists()) marker.writeText("1")
        } catch (e: Exception) {
            Log.w(CRASH_LOG_TAG, "failed to write crash log marker", e)
        }

        val now = Date()
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(now)
        val baseName = "crash_${stamp}_android"
        var target: File? = null
        for (seq in 0 until 1000) {
            val suffix = if (seq == 0) "" else "_$seq"
            val candidate = File(dir, "$baseName$suffix.log")
            if (candidate.createNewFile()) {
                target = candidate
                break
            }
        }
        val file = target ?: return
        try {
            val report = sanitizeCrashLogText(buildReport(thread, throwable, now))
            FileOutputStream(file).use { out ->
                out.write(report.toByteArray(Charsets.UTF_8))
                out.flush()
                try {
                    out.fd.sync()
                } catch (_: Exception) {
                }
            }
        } catch (t: Throwable) {
            try {
                file.delete()
            } catch (_: Throwable) {
            }
            throw t
        }
        rotate(dir)
    }

    private data class CrashLogFile(
        val file: File,
        val timestamp: Long,
        val sequence: Long,
    )

    private fun parseCrashLogFile(file: File): CrashLogFile? {
        val match = crashLogFileNameRegex.matchEntire(file.name) ?: return null
        val timestamp =
            (match.groupValues[1] + match.groupValues[2] + match.groupValues[3])
                .toLongOrNull() ?: return null
        val sequenceText = match.groupValues[5]
        val sequence =
            if (sequenceText.isEmpty()) 0L
            else sequenceText.toLongOrNull() ?: Long.MAX_VALUE
        return CrashLogFile(file, timestamp, sequence)
    }

    private fun rotate(dir: File) {
        try {
            val files = (dir.listFiles() ?: return)
                .mapNotNull { file ->
                    if (!file.isFile) return@mapNotNull null
                    if (Files.isSymbolicLink(file.toPath())) return@mapNotNull null
                    parseCrashLogFile(file)
                }
                .sortedWith(
                    compareBy<CrashLogFile>(
                        { it.timestamp },
                        { it.sequence },
                        { it.file.name },
                    ),
                )
            var excess = files.size - MAX_CRASH_LOG_FILES
            for (entry in files) {
                if (excess <= 0) break
                if (entry.file.delete()) excess--
            }
        } catch (e: Exception) {
            Log.w(CRASH_LOG_TAG, "failed to rotate crash logs", e)
        }
    }
}
