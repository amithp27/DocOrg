package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import dev.docorg.docorg.source.ExperimentalDetachedSourceCleanup
import dev.docorg.docorg.storage.ExperimentalJoinedInvalidation
import dev.docorg.docorg.storage.ExperimentalPlaintextDocumentFile
import dev.docorg.docorg.storage.ExperimentalOriginalTargetTokens
import dev.docorg.docorg.storage.ExperimentalOriginalFileHint
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Default-off original Download candidate. System creates a NEW document while
 * locked; only selected local system providers, fresh native presence and the
 * exact bound store generation can open it. URI/path never crosses into Dart.
 * No delete/truncate/overwrite, persistable permission or automatic retry.
 */
class ExperimentalOriginalTargetBridge(
    private val activity:FlutterActivity,
    private val channel:MethodChannel,
    private val roots:ExperimentalRootKeyBridge,
    private val admitted:Boolean=false
) {
    companion object { private val detached=ExperimentalDetachedSourceCleanup() }
    private class Reply(private val result:MethodChannel.Result) {
        private val done=AtomicBoolean(false)
        fun success(value:Any?) { if(done.compareAndSet(false,true))try{result.success(value)}catch(_:Exception){} }
        fun error(code:String) { if(done.compareAndSet(false,true))try{result.error(code,"Original destination unavailable; cleanup may be required",null)}catch(_:Exception){} }
    }
    private class Job(val token:String,val request:Int,val selection:Reply) {
        val cancelled=AtomicBoolean(false)
        val busy=AtomicBoolean(false)
        val capability=AtomicReference<ExperimentalLocalDocumentCapability?>()
        val file=AtomicReference<ExperimentalPlaintextDocumentFile?>()
        @Volatile var enrollment:String?=null
        @Volatile var store:ByteArray?=null
        @Volatile var generation:Long?=null
        var interruption:CompletableFuture<Exception?>?=null
        var closing:CompletableFuture<Exception?>?=null
    }
    private val main=Handler(Looper.getMainLooper())
    private val io=Executors.newSingleThreadExecutor {Thread(it,"DocSafe original IO")}
    private val cleanup=Executors.newSingleThreadExecutor {Thread(it,"DocSafe original cleanup")}
    private val jobs=ConcurrentHashMap<String,Job>()
    private val requests=ConcurrentHashMap<Int,Job>()
    private val tokens=ExperimentalOriginalTargetTokens(4096)
    private var nextRequest=0x8000
    @Volatile private var foreground=false
    @Volatile private var destroyed=false
    init { channel.setMethodCallHandler(::handle) }
    private fun token(call:MethodCall):String {
        val id=call.argument<String>("destination")?:error("Destination required")
        check(id.matches(Regex("[0-9a-f]{32}"))&&id.any{it!='0'});return id
    }
    private fun remember(token:String) { tokens.retire(token) }
    private fun active(job:Job,bound:Boolean=true) {
        check(!destroyed&&foreground&&!job.cancelled.get()&&jobs[job.token]===job)
        if(bound)check(roots.acceptsStore(job.enrollment?:error("Enrollment required"),
            job.store?:error("Store required"),job.generation?:error("Presence required")))
    }
    private fun revoke(job:Job) {
        if(job.cancelled.compareAndSet(false,true)) {
            main.post {
                requests.remove(job.request,job)
                try{activity.finishActivity(job.request)}catch(_:Exception){}
                job.selection.error("cancelled")
                try{channel.invokeMethod("revoked",job.token)}catch(_:Exception){}
            }
        }
    }
    private fun interrupt(job:Job):CompletableFuture<Exception?> {
        revoke(job)
        synchronized(job) {
            job.interruption?.let{return it}
            val result=CompletableFuture<Exception?>();job.interruption=result
            cleanup.execute {
                var failure:Exception?=null
                fun attempt(action:()->Unit){try{action()}catch(error:Exception){failure=failure?:error}}
                attempt{job.capability.get()?.interrupt()}
                attempt{job.file.get()?.interrupt()}
                val drained=CompletableFuture<Unit>();io.execute{drained.complete(Unit)};drained.join()
                // A selected URI/helper can have been installed after the first
                // snapshot. Join exact late owners before acknowledging.
                attempt{job.capability.get()?.interrupt()}
                attempt{job.file.get()?.interrupt()}
                if(failure!=null)synchronized(job){job.interruption=null}
                result.complete(failure)
            };return result
        }
    }
    private fun close(job:Job):CompletableFuture<Exception?> {
        synchronized(job) {
            job.closing?.let{return it}
            val result=CompletableFuture<Exception?>();job.closing=result
            interrupt(job).whenComplete { failure,unexpected ->
                var error=failure?:unexpected?.let{IOException("Original interruption pending",it)}
                try {
                    if(error==null) {
                        job.file.get()?.close()
                        job.capability.get()?.release()
                        job.file.set(null);job.capability.set(null)
                        job.store?.fill(0);job.store=null
                        jobs.remove(job.token,job);remember(job.token)
                    }
                }catch(problem:Exception){error=problem}
                if(error!=null)synchronized(job){job.closing=null}
                result.complete(error)
            };return result
        }
    }
    private fun handle(call:MethodCall,result:MethodChannel.Result) {
        val reply=Reply(result)
        var decoded:ByteArray?=null
        try {
            // This decoded codec buffer is ours even when admission, token or
            // bounds validation refuses. IO below receives a separate copy.
            if(call.method=="append")decoded=call.argument<ByteArray>("bytes")
            val token=token(call)
            if(call.method=="interrupt"||call.method=="close") {
                val job=jobs[token]
                if(job==null){remember(token);reply.success(true);return}
                val future=if(call.method=="close")close(job)else interrupt(job)
                future.whenComplete{error,unexpected->main.post {
                    if(error==null&&unexpected==null)reply.success(true)else reply.error("cleanup_required")
                }};return
            }
            if(call.method=="closeRead") {
                val job=jobs[token]
                if(job==null){reply.success(true);return}
                check(job.busy.compareAndSet(false,true))
                io.execute {
                    var failure:Exception?=null
                    try{job.file.get()?.close()}catch(error:Exception){failure=error}
                    finally{job.busy.set(false)}
                    val error=failure
                    main.post{if(error==null)reply.success(true)else reply.error("cleanup_required")}
                };return
            }
            check(!destroyed&&foreground&&Build.VERSION.SDK_INT>=30)
            if(!admitted){reply.error("not_admitted");return}
            if(call.method=="select") {
                val displayName=call.argument<String>("displayName")?:error("Display name required")
                val mediaType=call.argument<String>("mediaType")?:error("Media type required")
                check(ExperimentalOriginalFileHint.accepts(displayName,mediaType))
                check(jobs.isEmpty()&&nextRequest<=0x8fff)
                if(!detached.admit(this)) {
                    detached.retry{};reply.error("cleanup_required");return
                }
                check(tokens.admit(token))
                val job=Job(token,nextRequest++,reply)
                jobs[token]=job;requests[job.request]=job
                val intent=Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type=mediaType
                    putExtra(Intent.EXTRA_TITLE,displayName)
                    putExtra(Intent.EXTRA_LOCAL_ONLY,true)
                }
                try{activity.startActivityForResult(intent,job.request)}
                catch(error:Exception){revoke(job);throw error}
                return
            }
            val job=jobs[token]?:error("Unknown original destination")
            if(call.method=="authorize") {
                active(job,false)
                check(job.generation==null&&job.capability.get()!=null)
                val enrollment=call.argument<String>("enrollment")?:error("Enrollment required")
                check(enrollment.matches(Regex("[0-9a-f]{32}"))&&enrollment.any{it!='0'})
                val store=call.argument<ByteArray>("store")?.copyOf()?:error("Store required")
                check(store.size==16&&store.any{it.toInt()!=0})
                val generation=roots.authorizeStore(enrollment,store,false)
                roots.freshPresenceMillis(enrollment,store,generation)
                job.enrollment=enrollment;job.store=store;job.generation=generation
                active(job);reply.success(true);return
            }
            active(job)
            check(call.method in setOf("begin","append","seal","openRead","read"))
            check(job.busy.compareAndSet(false,true))
            var bytes:ByteArray?=null
            try {
                bytes=if(call.method=="append")decoded?.also {
                    check(it.isNotEmpty()&&it.size<=65536)
                }?.copyOf()?:error("Original bytes required")else null
                val owned=bytes
                val length=if(call.method=="begin") {
                    val value=call.argument<Any>("length")
                    check(value is Int||value is Long)
                    (value as Number).toLong()
                } else 0L
                if(call.method=="begin")check(length in 1..ExperimentalPlaintextDocumentFile.MAX_BYTES)
                io.execute {
                    var output:ByteArray?=null
                    try {
                        active(job)
                        when(call.method) {
                            "begin" -> {
                                check(job.file.get()==null)
                                val file=ExperimentalPlaintextDocumentFile(job.capability.get()!!.originalOpener(),length){active(job)}
                                job.file.set(file);file.begin()
                            }
                            "append" -> job.file.get()!!.append(owned!!)
                            "seal" -> job.file.get()!!.finishWrites()
                            "openRead" -> job.file.get()!!.openReadback()
                            "read" -> output=job.file.get()!!.read()
                        }
                        active(job)
                        val transferred=output;output=null
                        main.post {
                            try{active(job);reply.success(if(call.method=="read")transferred else true)}
                            catch(_:Exception){reply.error("cancelled")}
                            finally{transferred?.fill(0)}
                        }
                    }catch(_:Exception){revoke(job);main.post{reply.error("file_unavailable")}}
                    finally{owned?.fill(0);output?.fill(0);job.busy.set(false)}
                }
            }catch(error:Exception){bytes?.fill(0);job.busy.set(false);revoke(job);throw error}
        }catch(_:Exception){reply.error("file_unavailable")}
        finally{decoded?.fill(0)}
    }
    fun activityResult(request:Int,result:Int,data:Intent?):Boolean {
        if(request !in 0x8000 until nextRequest)return false
        val job=requests.remove(request)?:return true
        if(job.cancelled.get()||destroyed)return true
        if(result!=Activity.RESULT_OK||data?.data==null){job.selection.success(false);return true}
        val uri=data.data!!
        io.execute {
            try {
                check(!destroyed&&!job.cancelled.get()&&jobs[job.token]===job)
                val capability=ExperimentalLocalDocumentCapability.selected(activity,uri){active(job)}
                job.capability.set(capability)
                check(!destroyed&&!job.cancelled.get()&&jobs[job.token]===job)
                main.post {if(!job.cancelled.get()&&!destroyed)job.selection.success(true)else job.selection.error("cancelled")}
            }catch(_:Exception){revoke(job);main.post{job.selection.error("unsupported_location")}}
        };return true
    }
    fun resume(){foreground=true}
    fun revokeAll(complete:(Exception?)->Unit) {
        val selected=jobs.values.filter{it.generation!=null}
        selected.forEach(::revoke)
        val pending=selected.map(::close)
        CompletableFuture.allOf(*pending.toTypedArray()).whenComplete{_,unexpected->
            val error=unexpected?.let{IOException("Original cleanup pending",it)}?:pending.firstNotNullOfOrNull{it.getNow(null)}
            main.post{complete(error)}
        }
    }
    fun pause(){foreground=false;revokeAll{}}

    fun destroy() {
        if(destroyed)return
        destroyed=true;foreground=false;channel.setMethodCallHandler(null)
        jobs.values.forEach(::revoke)
        detached.retain(this,ExperimentalJoinedInvalidation.Group { done ->
            val pending=jobs.values.toList().map(::close)
            CompletableFuture.allOf(*pending.toTypedArray()).whenComplete{_,unexpected->
                val error=unexpected?.let{IOException("Original cleanup pending",it)}?:pending.firstNotNullOfOrNull{it.getNow(null)}
                // Even an empty job map may have a late worker/reply queued.
                cleanup.execute{io.execute{main.post {
                    if(error!=null||jobs.isNotEmpty())done.complete(error?:IOException("Original owner remains"))
                    else {io.shutdown();cleanup.shutdown();done.complete(null)}
                }}}
            }
        })
        detached.retry{}
    }
}
