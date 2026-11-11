package dev.docorg.docorg

import android.os.Build
import android.os.Handler
import android.os.Looper
import dev.docorg.docorg.storage.ExperimentalLocalRepairSource
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.channels.FileChannel
import java.nio.file.StandardOpenOption
import java.util.concurrent.CompletableFuture
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Debug-only public/ciphertext source, independent of OLD Keystore/account.
 * All paths are derived natively. No secret/plaintext/write/reset/delete API.
 * Gate stays false until owned repair orchestration/UI have passed their checks.
 */
class ExperimentalLocalRepairBridge(private val activity:FlutterActivity,
    private val channel:MethodChannel,private val admitted:Boolean=false,
    private val sync:ExperimentalStorageCoordinator.DirectorySync=ExperimentalStorageCoordinator.DirectorySync { path ->
        FileChannel.open(path,StandardOpenOption.READ).use{it.force(true)}
    }) {
    private class Reply(private val delegate:MethodChannel.Result) {
        private val done=AtomicBoolean(false)
        fun success(value:Any?){if(done.compareAndSet(false,true))try{delegate.success(value)}catch(_:Exception){}}
        fun error(code:String){if(done.compareAndSet(false,true))try{delegate.error(code,"Local repair source unavailable; original files kept",null)}catch(_:Exception){}}
    }
    private class Job(val token:String,val epoch:Long) {
        val revoked=AtomicBoolean(false)
        val notified=AtomicBoolean(false)
        val busy=AtomicBoolean(true)
        var source:ExperimentalLocalRepairSource?=null
        var joining:CompletableFuture<Exception?>?=null
    }
    private val main=Handler(Looper.getMainLooper())
    private val io=Executors.newSingleThreadExecutor{Thread(it,"DocSafe local repair IO")}
    private val current=AtomicReference<Job?>()
    // Tombstone even an interrupt received before its open, so a lost/reordered
    // request can never allocate after cleanup acknowledgment. Bounded lifetime.
    private val used=linkedSetOf<String>()
    @Volatile private var foreground=false
    @Volatile private var epoch=0L
    @Volatile private var destroyed=false
    init{channel.setMethodCallHandler(::handle)}
    private fun id(value:String?):String {
        check(value!=null&&value.matches(Regex("[0-9a-f]{32}"))&&value.any{it!='0'})
        return value
    }
    private fun active(job:Job) {
        check(!destroyed&&foreground&&epoch==job.epoch&&!job.revoked.get()&&current.get()===job)
    }
    private fun revoke(job:Job) {
        job.revoked.set(true);job.source?.requestCancellation()
        main.post {if(job.notified.compareAndSet(false,true))try{channel.invokeMethod("revoked",job.token)}catch(_:Exception){}}
    }
    private fun interrupt(job:Job):CompletableFuture<Exception?> {
        revoke(job)
        synchronized(job) {
            job.joining?.let{return it}
            val joined=CompletableFuture<Exception?>();job.joining=joined
            // Source is a local regular-file capability. Fast revocation above
            // precedes this worker barrier; stalled filesystem IO delays joins.
            io.execute {
                var failure:Exception?=null
                try{job.source?.close()}catch(error:Exception){failure=error}
                if(failure!=null)synchronized(job){job.joining=null}
                joined.complete(failure)
            }
            return joined
        }
    }
    private fun close(job:Job,complete:(Exception?)->Unit) {
        interrupt(job).whenComplete{failure,unexpected->main.post {
            val error=failure?:unexpected?.let{IllegalStateException("Repair cleanup failed",it)}
            if(error==null)current.compareAndSet(job,null)
            complete(error)
        }}
    }
    private fun handle(call:MethodCall,delegate:MethodChannel.Result) {
        val reply=Reply(delegate)
        try {
            val token=id(call.argument<String>("capability"))
            if(call.method=="interrupt"||call.method=="close") {
                val job=current.get()?.takeIf{it.token==token}
                if(job==null) {
                    check(used.contains(token)||used.size<256);used.add(token)
                    reply.success(null);return
                }
                if(call.method=="close")close(job){if(it==null)reply.success(null)else reply.error("cleanup_required")}
                else interrupt(job).whenComplete{failure,unexpected->main.post {
                    if(failure==null&&unexpected==null)reply.success(null)else reply.error("cleanup_required")
                }}
                return
            }
            check(admitted&&!destroyed&&foreground&&Build.VERSION.SDK_INT>=26)
            if(call.method=="open") {
                val locator=id(call.argument<String>("enrollment"))
                check(!used.contains(token)&&used.size<256&&current.get()==null)
                val job=Job(token,epoch);check(current.compareAndSet(null,job));used.add(token)
                try {
                    job.source=ExperimentalLocalRepairSource(activity.noBackupFilesDir.canonicalFile.toPath(),sync){active(job)}
                } catch(_:Exception) {revoke(job);reply.error("input_unavailable");return}
                execute(job,reply) {
                    val selected=job.source!!.begin(locator)
                    mapOf("capability" to token,"record" to selected.record(),"vault" to selected.vaultId(),
                        "enrollment" to selected.enrollmentId(),"key" to selected.keyId(),
                        "store" to selected.storeId(),"head" to selected.head())
                }
                return
            }
            val job=current.get();check(job!=null&&job.token==token);active(job)
            check(job.busy.compareAndSet(false,true))
            execute(job,reply) {
                when(call.method) {
                    "head"->job.source!!.head()
                    "openObject"->{job.source!!.beginObject(id(call.argument<String>("id")));null}
                    "read"->job.source!!.read()
                    "closeObject"->{job.source!!.closeObject();null}
                    else->throw IllegalArgumentException("Unknown repair source method")
                }
            }
        } catch(_:Exception){reply.error("invalid_request")}
    }
    private fun execute(job:Job,reply:Reply,action:()->Any?) {
        io.execute {
            var value:Any?=null;var failed=false
            try{active(job);value=action();active(job)}catch(_:Exception){failed=true;revoke(job)}
            val result=value;val failure=failed
            main.post {
                try {
                    if(failure)reply.error("input_unavailable")
                    else {active(job);reply.success(result)}
                } catch(_:Exception){reply.error("cancelled")}
                finally{job.busy.set(false)} // Bound replies as well as worker IO.
            }
        }
    }
    fun resume(){if(!destroyed)foreground=true}
    fun revokeAll(complete:(Exception?)->Unit) {
        val job=current.get();if(job==null){complete(null);return}
        close(job,complete)
    }
    fun pause(){foreground=false;epoch++;revokeAll{}}
    fun destroy(){
        if(destroyed)return
        destroyed=true;foreground=false;epoch++;channel.setMethodCallHandler(null)
        revokeAll{io.shutdown()}
    }
}
