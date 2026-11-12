package dev.docorg.docorg

import android.content.Intent
import android.content.ClipData
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import dev.docorg.docorg.storage.ExperimentalOriginalFileHint
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.concurrent.Executors

/** Explicit debug pilot. Bounded chunked verified copy to a private temporary
 * cache, then a user-chosen recipient gets only a read grant to that one file.
 * No wallet path, keys, global storage permission or automatic sending.
 */
class ExperimentalShareTargetBridge(private val activity: FlutterActivity, private val channel: MethodChannel,
    private val roots: ExperimentalRootKeyBridge) {
    private class Job(val token: String, val file: File, val media: String) {
        var expected = 0L; var written = 0L; var sealed = false; var closed = false
        var output: FileOutputStream? = null; var input: FileInputStream? = null
        var enrollment: String? = null; var store: ByteArray? = null; var generation: Long? = null
    }
    private val io = Executors.newSingleThreadExecutor { Thread(it, "DocSafe share IO") }
    private val main = Handler(Looper.getMainLooper())
    private val jobs = linkedMapOf<String, Job>() // io confined
    private var destroyed = false
    private val root get() = File(activity.cacheDir, "docsafe-share")
    init {
        io.execute { root.listFiles()?.filter { System.currentTimeMillis() - it.lastModified() !in 0..DocSafeShareProvider.TTL_MILLIS }?.forEach { it.deleteRecursively() } }
        channel.setMethodCallHandler(::handle)
    }
    private fun active(job: Job) {
        check(!destroyed && roots.acceptsStore(job.enrollment ?: error("Store required"), job.store ?: error("Store required"), job.generation ?: error("Store required")))
    }
    private fun remove(job: Job) {
        job.output?.close(); job.output = null; job.input?.close(); job.input = null
        job.store?.fill(0); job.store = null
        job.file.parentFile?.deleteRecursively(); jobs.remove(job.token)
    }
    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val decoded = if(call.method == "append") call.argument<ByteArray>("bytes") else null
        val bytes = decoded?.copyOf(); decoded?.fill(0)
        io.execute {
            try {
                check(BuildConfig.DOCSAFE_SOURCE_PILOT && !destroyed)
                val token = call.argument<String>("destination") ?: error("Owner required")
                check(token.matches(Regex("[0-9a-f]{32}")) && token.any { it != '0' })
                var response: Any? = true
                if(call.method == "select") {
                    check(jobs.size < 4 && !jobs.containsKey(token))
                    val name = call.argument<String>("displayName") ?: error("Name required")
                    val mime = call.argument<String>("mediaType") ?: error("Type required")
                    check(ExperimentalOriginalFileHint.accepts(name, mime) && name != "." && name != ".." && '/' !in name && '\\' !in name)
                    val dir = File(root, token); check(dir.mkdirs())
                    jobs[token] = Job(token, File(dir, name), mime)
                } else {
                    val job = jobs[token]
                    if(job == null && call.method in setOf("close", "interrupt", "closeRead")) { main.post { result.success(true) }; return@execute }
                    check(job != null)
                    when(call.method) {
                        "authorize" -> {
                            check(job.generation == null && !job.closed)
                            val enrollment = call.argument<String>("enrollment") ?: error("Enrollment required")
                            val store = call.argument<ByteArray>("store")?.copyOf() ?: error("Store required")
                            job.generation = roots.authorizeStore(enrollment, store, false); job.enrollment = enrollment; job.store = store
                        }
                        "begin" -> {
                            active(job); check(job.output == null && !job.closed && job.expected == 0L)
                            val length = (call.argument<Any>("length") as Number).toLong(); check(length in 1..250L*1024*1024)
                            check(job.file.createNewFile()); job.expected = length; job.output = FileOutputStream(job.file, false)
                        }
                        "append" -> {
                            active(job); check(!job.sealed && !job.closed && bytes != null && bytes.isNotEmpty() && bytes.size <= 65536 && job.written + bytes.size <= job.expected)
                            job.output!!.write(bytes); job.written += bytes.size
                        }
                        "seal" -> {
                            active(job); check(!job.sealed && !job.closed && job.written == job.expected && job.expected > 0)
                            job.output!!.fd.sync(); job.output!!.close(); job.output = null; job.sealed = true
                        }
                        "openRead" -> { active(job); check(job.sealed && !job.closed && job.input == null); job.input = FileInputStream(job.file) }
                        "read" -> {
                            active(job); check(!job.closed)
                            val buffer = ByteArray(65536); val n = job.input!!.read(buffer)
                            response = if(n < 0) null else buffer.copyOf(n); buffer.fill(0)
                        }
                        "closeRead" -> { job.input?.close(); job.input = null }
                        "interrupt" -> { if(!job.sealed) remove(job) else { job.input?.close(); job.input = null; job.output?.close(); job.output = null } }
                        "close" -> {
                            job.input?.close(); job.input = null; job.output?.close(); job.output = null; job.closed = true
                            if(!job.sealed) remove(job)
                            else main.postDelayed({ io.execute { if(jobs[token] === job) remove(job) } }, DocSafeShareProvider.TTL_MILLIS)
                        }
                        "publish" -> {
                            active(job); check(job.sealed && job.closed && job.file.length() == job.expected)
                            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.share", job.file)
                            main.post {
                                try {
                                    active(job)
                                    val send = Intent(Intent.ACTION_SEND).apply {
                                        type = job.media; putExtra(Intent.EXTRA_STREAM, uri)
                                        clipData = ClipData.newRawUri("Document", uri)
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    }
                                    activity.startActivity(Intent.createChooser(send, "Share document"))
                                    main.postDelayed({ activity.revokeUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION) }, DocSafeShareProvider.TTL_MILLIS)
                                    result.success(true)
                                } catch(_: Exception) { result.error("share_unavailable", "Unable to open share apps", null) }
                            }
                            return@execute
                        }
                        else -> error("Unknown operation")
                    }
                }
                val value = response
                main.post { try { result.success(value) } finally { (value as? ByteArray)?.fill(0) } }
            } catch(_: Exception) { main.post { result.error("share_unavailable", "Sharing did not finish", null) } }
            finally { bytes?.fill(0) }
        }
    }
    fun destroy() {
        destroyed = true; channel.setMethodCallHandler(null)
        io.execute { jobs.values.toList().forEach { if(!it.sealed || !it.closed) remove(it) }; /* published leases expire in the provider too */ }
    }
}
