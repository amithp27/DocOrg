package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import dev.docorg.docorg.storage.ExperimentalRecoveryKitInput
import dev.docorg.docorg.storage.ExperimentalSelectedArchiveInput
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Standalone read-only recovery inputs. Possession/explicit local selection,
 * NOT old vault authentication: otherwise a lost-device key could not recover.
 * New enrollment root wrapping must separately require actual OS authentication.
 * No URI/path/root/secret enters method arguments; no write/delete permission.
 */
class ExperimentalRestoreFileBridge(private val activity:FlutterActivity,
    private val channel:MethodChannel,private val admitted:Boolean=false) {
    private class Reply(private val delegate:MethodChannel.Result):MethodChannel.Result {
        private val done=AtomicBoolean(false)
        private fun once(action:()->Unit){if(done.compareAndSet(false,true))try{action()}catch(_:Exception){}}
        override fun success(result:Any?)=once{delegate.success(result)}
        override fun error(code:String,message:String?,details:Any?)=once{delegate.error(code,message,details)}
        override fun notImplemented()=once{delegate.notImplemented()}
    }
    private enum class Kind { KEY, ARCHIVE }
    private class Job(val token:String,val kind:Kind,val request:Int,val selection:Reply) {
        val cancelled=AtomicBoolean(false)
        val notified=AtomicBoolean(false)
        val busy=AtomicBoolean(false)
        val capability=AtomicReference<ExperimentalLocalDocumentCapability?>()
        val key=AtomicReference<ExperimentalRecoveryKitInput?>()
        val archive=AtomicReference<ExperimentalSelectedArchiveInput?>()
        val replyBytes=AtomicReference<ByteArray?>()
        @Volatile var selected=false
        @Volatile var generation:Long?=null
        var interruption:CompletableFuture<Exception?>?=null
        var closing:CompletableFuture<Exception?>?=null
    }
    private val main=Handler(Looper.getMainLooper())
    private val io=Executors.newSingleThreadExecutor{Thread(it,"DocSafe restore input IO")}
    private val cleanup=Executors.newSingleThreadExecutor{Thread(it,"DocSafe restore input cleanup")}
    private val jobs=ConcurrentHashMap<String,Job>()
    private val requests=ConcurrentHashMap<Int,Job>()
    // Bounded by the4096 unique Activity requests; never reuse a selected token.
    private val used=linkedSetOf<String>()
    private var nextRequest=0x4000
    @Volatile private var epoch=0L
    @Volatile private var foreground=false
    @Volatile private var destroyed=false
    init{channel.setMethodCallHandler(::handle)}
    private fun token(call:MethodCall,name:String="capability"):String {
        val token=call.argument<String>(name)
        check(token!=null&&token.matches(Regex("[0-9a-f]{32}"))&&token.any{it!='0'})
        return token
    }
    private fun active(job:Job,bound:Boolean=true) {
        check(!destroyed&&foreground&&!job.cancelled.get()&&jobs[job.token]===job)
        if(bound)check(job.generation!=null&&job.generation==epoch)
    }
    private fun revoke(job:Job) {
        job.cancelled.set(true)
        job.replyBytes.getAndSet(null)?.fill(0)
        main.post {
            if(job.notified.compareAndSet(false,true))try{channel.invokeMethod("revoked",job.token)}catch(_:Exception){}
            requests.remove(job.request,job)
            try{activity.finishActivity(job.request)}catch(_:Exception){}
            job.selection.error("cancelled","Restore file selection cancelled",null)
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
                attempt{job.key.get()?.interrupt()}
                attempt{job.archive.get()?.interrupt()}
                val barrier=CompletableFuture<Unit>();io.execute{barrier.complete(Unit)};barrier.join()
                attempt{job.key.get()?.interrupt()}
                attempt{job.archive.get()?.interrupt()}
                failure=failure?:job.capability.get()?.acquisitionFailure
                if(failure!=null)synchronized(job){job.interruption=null}
                result.complete(failure)
            };return result
        }
    }
    private fun close(job:Job):CompletableFuture<Exception?> {
        synchronized(job) {
            job.closing?.let{return it}
            val result=CompletableFuture<Exception?>();job.closing=result
            interrupt(job).whenComplete{failure,unexpected->
                var error=failure?:unexpected?.let{IOException("Restore input cleanup failed",it)}
                if(error==null)try{job.key.get()?.close()}catch(problem:Exception){error=problem}
                if(error==null)try{job.archive.get()?.close()}catch(problem:Exception){error=problem}
                if(error==null)try{job.capability.get()?.release()}catch(problem:Exception){error=problem}
                if(error==null){job.capability.set(null);jobs.remove(job.token,job)}
                else synchronized(job){job.closing=null}
                result.complete(error)
            };return result
        }
    }
    private fun handle(call:MethodCall,delegate:MethodChannel.Result) {
        val reply=Reply(delegate)
        try {
            if(call.method=="bindArchive") {
                check(admitted&&!destroyed&&foreground&&Build.VERSION.SDK_INT>=30)
                val archive=jobs[token(call,"archive")]
                check(archive!=null&&archive.kind==Kind.ARCHIVE&&jobs.values.none{it.kind==Kind.KEY})
                active(archive,false);check(archive.selected&&archive.generation==null)
                archive.generation=epoch;reply.success(mapOf("archive" to archive.token));return
            }
            if(call.method=="bindKey") {
                check(admitted&&!destroyed&&foreground&&Build.VERSION.SDK_INT>=30)
                val key=jobs[token(call,"key")]
                check(key!=null&&key.kind==Kind.KEY&&jobs.values.none{it.kind==Kind.ARCHIVE})
                active(key,false);check(key.selected&&key.generation==null)
                key.generation=epoch;reply.success(mapOf("key" to key.token));return
            }
            if(call.method=="bindInputs") {
                check(admitted&&!destroyed&&foreground&&Build.VERSION.SDK_INT>=30)
                val key=jobs[token(call,"key")]
                val archive=jobs[token(call,"archive")]
                check(key!=null&&archive!=null&&key.kind==Kind.KEY&&archive.kind==Kind.ARCHIVE)
                active(key,false);active(archive,false)
                check(key.selected&&archive.selected&&key.generation==null&&archive.generation==null)
                key.generation=epoch;archive.generation=epoch
                reply.success(mapOf("key" to key.token,"archive" to archive.token));return
            }
            val token=token(call)
            if(call.method=="interrupt"||call.method=="close") {
                val job=jobs[token]
                if(job==null){
                    check(used.contains(token)||used.size<4096);used.add(token)
                    reply.success(null);return
                }
                val pending=if(call.method=="close")close(job)else interrupt(job)
                pending.whenComplete{error,unexpected->main.post{
                    if(error==null&&unexpected==null)reply.success(null)
                    else reply.error("cleanup_required","Restore input cleanup remains owned",null)
                }};return
            }
            check(admitted&&!destroyed&&foreground&&Build.VERSION.SDK_INT>=30)
            if(call.method=="chooseKey"||call.method=="chooseArchive") {
                val kind=if(call.method=="chooseKey")Kind.KEY else Kind.ARCHIVE
                check(nextRequest<=0x4fff&&used.size<4096&&!used.contains(token)&&jobs.values.none{
                    it.kind==kind||it.generation!=null||it.cancelled.get()})
                val job=Job(token,kind,nextRequest++,reply);check(jobs.putIfAbsent(token,job)==null)
                used.add(token);requests[job.request]=job
                val intent=Intent(Intent.ACTION_OPEN_DOCUMENT).apply{
                    addCategory(Intent.CATEGORY_OPENABLE);type=if(kind==Kind.KEY)"text/plain" else "application/octet-stream"
                    putExtra(Intent.EXTRA_LOCAL_ONLY,true);addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                try{activity.startActivityForResult(intent,job.request)}catch(_:Exception){
                    requests.remove(job.request,job);jobs.remove(token,job)
                    reply.error("file_unavailable","System file selection unavailable",null)
                };return
            }
            val job=jobs[token]?:error("Unknown restore input");active(job);check(job.selected)
            check(job.busy.compareAndSet(false,true))
            try {
                val capability=job.capability.get()?:error("Missing selected input")
                when(call.method) {
                    "readKey"->{check(job.kind==Kind.KEY&&job.key.get()==null)
                        job.key.set(ExperimentalRecoveryKitInput(object:ExperimentalRecoveryKitInput.Opener{
                            override fun openReader()=capability.openReader()
                            override fun interrupt()=capability.interrupt()
                        }){active(job)})}
                    "openArchive"->{check(job.kind==Kind.ARCHIVE&&job.archive.get()==null)
                        job.archive.set(ExperimentalSelectedArchiveInput(object:ExperimentalSelectedArchiveInput.Opener{
                            override fun openReader()=capability.openReader()
                            override fun interrupt()=capability.interrupt()
                        }){active(job)})}
                    "readArchive"->check(job.kind==Kind.ARCHIVE&&job.archive.get()!=null)
                    else->error("Unsupported restore input operation")
                }
                io.execute {
                    var output:Any?=null;var failure:Exception?=null
                    try {
                        active(job)
                        output=when(call.method){
                            "readKey"->job.key.get()!!.read()
                            "openArchive"->job.archive.get()!!.begin()
                            else->job.archive.get()!!.read()
                        }
                        if(output is ByteArray)job.replyBytes.set(output)
                        active(job)
                    }catch(error:Exception){
                        failure=error
                        val rejected=output as? ByteArray
                        rejected?.fill(0)
                        if(rejected!=null)job.replyBytes.compareAndSet(rejected,null)
                        output=null // Clear late owned key copies before the IO barrier joins.
                    }
                    val value=output;val error=failure
                    main.post {
                        try{active(job);if(error!=null)throw error;reply.success(value)}
                        catch(_:Exception){reply.error("file_unavailable","Restore input operation did not finish",null)}
                        finally{if(value is ByteArray){value.fill(0);job.replyBytes.compareAndSet(value,null)};job.busy.set(false)}
                    }
                }
            }catch(error:Exception){job.busy.set(false);throw error}
        }catch(_:Exception){reply.error("file_unavailable","Restore input operation unavailable",null)}
    }
    fun activityResult(request:Int,result:Int,data:Intent?):Boolean {
        if(request !in 0x4000 until nextRequest)return false
        val job=requests.remove(request)?:return true
        if(job.cancelled.get()||destroyed)return true
        if(result!=Activity.RESULT_OK||data?.data==null) {
            jobs.remove(job.token,job);job.selection.success(mapOf("capability" to job.token,"selected" to false));return true
        }
        val uri=data.data!!
        io.execute {
            var failure:Exception?=null
            try {
                check(!destroyed&&!job.cancelled.get()&&jobs[job.token]===job)
                job.capability.set(ExperimentalLocalDocumentCapability.selected(activity,uri){active(job)})
                check(!destroyed&&!job.cancelled.get()&&jobs[job.token]===job)
            }catch(error:Exception){failure=error}
            val error=failure
            main.post {
                if(job.cancelled.get()||destroyed)job.selection.error("cancelled","Restore selection cancelled",null)
                else if(error!=null)job.selection.error("unsupported_location","Choose a local file",null)
                else{job.selected=true;job.selection.success(mapOf("capability" to job.token,"selected" to true))}
            }
        };return true
    }
    fun resume(){foreground=true}
    fun revokeAll(complete:(Exception?)->Unit) {
        epoch++
        val selected=jobs.values.filter{it.generation!=null};selected.forEach(::revoke)
        val futures=selected.map(::close)
        CompletableFuture.allOf(*futures.toTypedArray()).whenComplete{_,unexpected->
            val error=unexpected?.let{IOException("Restore cleanup failed",it)}?:futures.firstNotNullOfOrNull{it.getNow(null)}
            main.post{complete(error)}
        }
    }
    fun pause(){foreground=false;revokeAll{}}
    fun destroy() {
        destroyed=true;foreground=false;epoch++;channel.setMethodCallHandler(null)
        val futures=jobs.values.toList().map(::close)
        CompletableFuture.allOf(*futures.toTypedArray()).whenComplete{_,_->if(jobs.isEmpty()){io.shutdown();cleanup.shutdown()}}
    }
}
