package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.system.Os
import android.system.OsConstants
import dev.docorg.docorg.storage.ExperimentalEncryptedArchiveFile
import dev.docorg.docorg.storage.ExperimentalPublishedArchiveInput
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.nio.file.attribute.PosixFilePermissions
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Debug-only ciphertext handoff candidate. Caller supplies opaque capabilities,
 * enrolled-store identity and published archive ID/count, never URI/path/key.
 * Choosers finish while locked; bind target to fresh actual native presence
 * BEFORE a potentially long private export, then open/write under same live
 * generation. SOURCE uses a one-use published continuation or fresh presence.
 */
class ExperimentalArchiveHandoffBridge(private val activity:FlutterActivity,
    private val channel:MethodChannel,private val roots:ExperimentalRootKeyBridge,
    private val authorizePublishedRead:(String,ByteArray,Long,String)->Unit,
    private val admitted:Boolean=false) {
    private enum class Kind { TARGET,SOURCE }
    private class Reply(private val delegate:MethodChannel.Result):MethodChannel.Result {
        private val done=AtomicBoolean(false)
        private fun once(action:()->Unit){if(done.compareAndSet(false,true))try{action()}catch(_:Exception){}}
        override fun success(result:Any?)=once{delegate.success(result)}
        override fun error(code:String,message:String?,details:Any?)=once{delegate.error(code,message,details)}
        override fun notImplemented()=once{delegate.notImplemented()}
    }
    private class Job(val token:String,val kind:Kind,val request:Int=-1,val selection:Reply?=null) {
        val cancelled=AtomicBoolean(false)
        val notified=AtomicBoolean(false)
        val busy=AtomicBoolean(false)
        val capability=AtomicReference<ExperimentalLocalDocumentCapability?>()
        val target=AtomicReference<ExperimentalEncryptedArchiveFile?>()
        val source=AtomicReference<ExperimentalPublishedArchiveInput?>()
        val lease=AtomicReference<ExperimentalStorageCoordinator.Lease?>()
        @Volatile var enrollment:String?=null
        @Volatile var store:ByteArray?=null
        @Volatile var generation:Long?=null
        @Volatile var acquisitionFailure:Exception?=null
        @Volatile var unjoinedDirectory:java.io.FileDescriptor?=null
        var interruption:CompletableFuture<Exception?>?=null
        var closing:CompletableFuture<Exception?>?=null
    }
    private val main=Handler(Looper.getMainLooper())
    private val io=Executors.newSingleThreadExecutor {Thread(it,"DocSafe encrypted handoff IO")}
    private val cleanup=Executors.newSingleThreadExecutor {Thread(it,"DocSafe encrypted handoff cleanup")}
    private val jobs=ConcurrentHashMap<String,Job>()
    private val requests=ConcurrentHashMap<Int,Job>()
    private val retired=linkedSetOf<String>()
    private var nextRequest=0x6000 // Separate from source5D31/32 and recovery7000..7fff.
    @Volatile private var foreground=false
    @Volatile private var destroyed=false
    init {channel.setMethodCallHandler(::handle)}
    private fun id(value:String?):String {
        check(value!=null&&value.matches(Regex("[0-9a-f]{32}"))&&value.any{it!='0'});return value
    }
    private fun remember(token:String){synchronized(retired){retired.add(token);while(retired.size>128)retired.remove(retired.first())}}
    private fun reserve(job:Job) {
        check(!destroyed&&jobs.values.none{it.kind==job.kind})
        synchronized(retired){check(job.token !in retired)}
        check(jobs.size<2&&jobs.putIfAbsent(job.token,job)==null)
    }
    private fun active(job:Job,scope:Boolean=true) {
        check(!destroyed&&foreground&&!job.cancelled.get()&&jobs[job.token]===job)
        if(scope)check(roots.acceptsStore(job.enrollment?:error("Scope unavailable"),
            job.store?:error("Store unavailable"),job.generation?:error("Generation unavailable")))
    }
    private fun bind(job:Job,call:MethodCall,fresh:Boolean):Long {
        check(job.generation==null);active(job,false)
        val enrollment=id(call.argument<String>("enrollment"))
        val store=call.argument<ByteArray>("store")?.copyOf()?:error("Store required")
        check(store.size==16&&store.any{it.toInt()!=0})
        val generation=roots.authorizeStore(enrollment,store,false)
        if(fresh)roots.freshPresenceMillis(enrollment,store,generation)
        job.enrollment=enrollment;job.store=store;job.generation=generation
        return generation
    }
    private fun privateRoot(job:Job):Path {
        var path=activity.noBackupFilesDir.canonicalFile.toPath()
        val store=job.store?:error("Store unavailable")
        for(name in listOf("docsafe-archive-candidates",store.joinToString(""){String.format(java.util.Locale.ROOT,"%02x",it.toInt() and 255)})) {
            path=path.resolve(name)
            check(Files.isDirectory(path,LinkOption.NOFOLLOW_LINKS)&&path==path.toRealPath())
            check(Files.getPosixFilePermissions(path)==PosixFilePermissions.fromString("rwx------"))
            check(Os.stat(path.toString()).st_uid==android.os.Process.myUid())
        }
        return path // Never create a missing archive directory on read.
    }
    private fun syncDirectory(job:Job,path:Path) {
        val fd=Os.open(path.toString(),OsConstants.O_RDONLY or OsConstants.O_CLOEXEC or OsConstants.O_NOFOLLOW,0)
        var failure:Exception?=null
        try{check(OsConstants.S_ISDIR(Os.fstat(fd).st_mode));Os.fsync(fd)}catch(error:Exception){failure=error}
        try{Os.close(fd)}catch(error:Exception) {
            job.unjoinedDirectory=fd
            val unjoined=IOException("Archive source directory close needs reconciliation",error)
            job.acquisitionFailure=unjoined;throw unjoined
        }
        failure?.let{throw it}
    }
    private fun revoke(job:Job) {
        job.cancelled.set(true)
        main.post {
            if(job.notified.compareAndSet(false,true))try{channel.invokeMethod("revoked",job.token)}catch(_:Exception){}
            if(job.request>=0) {
                requests.remove(job.request,job)
                try{activity.finishActivity(job.request)}catch(_:Exception){}
            }
            job.selection?.error("cancelled","Backup selection cancelled",null)
        }
    }
    private fun interrupt(job:Job):CompletableFuture<Exception?> {
        revoke(job)
        synchronized(job) {
            job.interruption?.let{return it}
            val result=CompletableFuture<Exception?>();job.interruption=result
            cleanup.execute {
                var failure:Exception?=null
                try{job.capability.get()?.interrupt()}catch(error:Exception){failure=error}
                try{job.target.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                try{job.source.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                val barrier=CompletableFuture<Unit>();io.execute{barrier.complete(Unit)};barrier.join()
                try{job.target.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                try{job.source.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                failure=failure?:job.acquisitionFailure?:job.capability.get()?.acquisitionFailure
                if(failure!=null)synchronized(job){job.interruption=null}
                result.complete(failure)
            }
            return result
        }
    }
    private fun close(job:Job):CompletableFuture<Exception?> {
        synchronized(job) {
            job.closing?.let{return it}
            val result=CompletableFuture<Exception?>();job.closing=result
            interrupt(job).whenComplete { failure,unexpected ->
                var error=failure?:unexpected?.let{IOException("Archive handoff cleanup failed",it)}
                if(error==null)try{job.target.get()?.close()}catch(problem:Exception){error=problem}
                if(error==null)try {
                    if(job.source.get()!=null)job.source.get()!!.close()else job.lease.get()?.close()
                    job.lease.set(null)
                }catch(problem:Exception){error=problem}
                if(error==null)try{job.capability.get()?.release()}catch(problem:Exception){error=problem}
                if(error==null) {
                    job.capability.set(null);job.store?.fill(0);job.store=null
                    jobs.remove(job.token,job);remember(job.token)
                }else synchronized(job){job.closing=null}
                result.complete(error)
            }
            return result
        }
    }
    private fun handle(call:MethodCall,delegate:MethodChannel.Result) {
        val reply=Reply(delegate)
        try {
            val token=id(call.argument<String>("capability"))
            if(call.method=="interrupt"||call.method=="close") {
                val job=jobs[token]
                if(job==null){remember(token);reply.success(null);return}
                val future=if(call.method=="close")close(job)else interrupt(job)
                future.whenComplete{error,unexpected->main.post {
                    if(error==null&&unexpected==null)reply.success(null)
                    else reply.error("cleanup_required","Backup file cleanup remains owned",null)
                }};return
            }
            if(call.method=="closeRead") {
                val job=jobs[token]
                if(job==null){reply.success(null);return}
                check(job.kind==Kind.TARGET&&job.busy.compareAndSet(false,true))
                io.execute {
                    var error:Exception?=null
                    try{job.target.get()?.closeReadback()}catch(failure:Exception){error=failure}
                    finally{job.busy.set(false)}
                    val failure=error
                    main.post{if(failure==null)reply.success(null)else reply.error("cleanup_required","Backup reader close remains owned",null)}
                };return // Cleanup remains available after root/background revocation.
            }
            check(!destroyed&&foreground&&Build.VERSION.SDK_INT>=30)
            if(!admitted){reply.error("not_admitted","Encrypted handoff adapter is not admitted",null);return}
            if(call.method=="chooseTarget") {
                check(nextRequest<=0x6fff)
                val job=Job(token,Kind.TARGET,nextRequest++,reply);reserve(job);requests[job.request]=job
                val intent=Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE);type="application/octet-stream"
                    putExtra(Intent.EXTRA_TITLE,"DocSafe backup.dsafe");putExtra(Intent.EXTRA_LOCAL_ONLY,true)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                }
                try{activity.startActivityForResult(intent,job.request)}catch(_:Exception) {
                    requests.remove(job.request,job);jobs.remove(token,job);remember(token)
                    reply.error("file_unavailable","Backup file picker unavailable",null)
                };return
            }
            if(call.method=="createSource") {
                val archive=id(call.argument<String>("archive"));val rawLength=call.argument<Any>("length")
                check(rawLength is Int||rawLength is Long)
                val length=(rawLength as Number).toLong();check(length in 1..ExperimentalEncryptedArchiveFile.MAX_BYTES)
                val job=Job(token,Kind.SOURCE);reserve(job)
                bind(job,call,false)
                authorizePublishedRead(job.enrollment!!,job.store!!,job.generation!!,archive)
                io.execute {
                    try {
                        active(job);val root=privateRoot(job)
                        val lease=try{ExperimentalStorageCoordinator.acquire(root){syncDirectory(job,it)}}
                        catch(error:Exception) {
                            // Coordinator acquire may fail before returning its
                            // lease. Suppressed cleanup failure is NOT evidence
                            // that locks/descriptors were released. Keep exact
                            // native admission for process reconciliation.
                            if(error.suppressed.isNotEmpty())job.acquisitionFailure=
                                IOException("Archive source acquisition cleanup needs reconciliation",error)
                            throw error
                        }
                        job.lease.set(lease) // Retain BEFORE any further constructor/open IO.
                        active(job)
                        val source=ExperimentalPublishedArchiveInput(root,archive,length,lease){active(job)}
                        job.source.set(source);source.begin();active(job)
                        main.post {try{active(job);reply.success(mapOf("capability" to token))}
                            catch(_:Exception){reply.error("file_unavailable","Backup source unavailable",null)}}
                    }catch(_:Exception){main.post{reply.error("file_unavailable","Backup source unavailable",null)}}
                };return
            }
            val job=jobs[token]?:error("Unknown backup capability")
            if(call.method=="bindTarget") {
                check(job.kind==Kind.TARGET&&job.capability.get()!=null)
                bind(job,call,true);reply.success(null);return
            }
            active(job);check(job.busy.compareAndSet(false,true))
            try {
                val bytes=if(call.method=="append")call.argument<ByteArray>("bytes")?.also{
                    check(it.isNotEmpty()&&it.size<=65536)}?.copyOf()?:error("Ciphertext chunk required")else null
                check(call.method in setOf("beginWrite","append","seal","openRead","read","describeTarget"))
                if(job.kind==Kind.SOURCE)check(call.method=="read")
                io.execute {
                    var value:Any?=null;var failure:Exception?=null
                    try {
                        active(job)
                        if(job.kind==Kind.SOURCE)value=(job.source.get()?:error("Source unavailable")).read()
                        else {
                            if(call.method=="describeTarget") {
                                check(job.target.get()==null)
                                value=(job.capability.get()?:error("Target unavailable")).describeSelection()
                            } else if(call.method=="beginWrite") {
                                check(job.target.get()==null)
                                val target=ExperimentalEncryptedArchiveFile(job.capability.get()?:error("Target unavailable")){active(job)}
                                job.target.set(target);target.begin()
                            } else {
                                val target=job.target.get()?:error("Target not started")
                                when(call.method) {
                                    "append"->target.append(bytes!!)
                                    "seal"->target.finishWrites()
                                    "openRead"->target.openReadback()
                                    "read"->value=target.read()
                                }
                            }
                        }
                        active(job)
                    }catch(error:Exception){failure=error}
                    finally{job.busy.set(false)}
                    val output=value;val error=failure
                    main.post {try{active(job);if(error!=null)throw error;reply.success(output)}
                        catch(_:Exception){reply.error("file_unavailable","Backup file operation did not finish",null)}}
                }
            }catch(error:Exception){job.busy.set(false);throw error}
        }catch(_:Exception){reply.error("file_unavailable","Backup file operation unavailable",null)}
    }
    fun activityResult(request:Int,result:Int,data:Intent?):Boolean {
        if(request !in 0x6000 until nextRequest)return false
        val job=requests.remove(request)?:return true
        if(job.cancelled.get()||destroyed)return true
        if(result!=Activity.RESULT_OK||data?.data==null) {
            jobs.remove(job.token,job);remember(job.token)
            job.selection?.success(mapOf("capability" to job.token,"selected" to false));return true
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
                if(job.cancelled.get()||destroyed)job.selection?.error("cancelled","Backup selection cancelled",null)
                else if(error!=null)job.selection?.error("unsupported_location","Choose a local file location",null)
                else job.selection?.success(mapOf("capability" to job.token,"selected" to true))
            }
        };return true
    }
    fun resume(){foreground=true}
    fun revokeAll(complete:(Exception?)->Unit) {
        val selected=jobs.values.filter{it.generation!=null};selected.forEach(::revoke)
        val futures=selected.map(::close)
        CompletableFuture.allOf(*futures.toTypedArray()).whenComplete{_,unexpected->
            val error=unexpected?.let{IOException("Backup cleanup failed",it)}?:futures.firstNotNullOfOrNull{it.getNow(null)}
            main.post{complete(error)}
        }
    }
    fun pause(){foreground=false;revokeAll{}}
    fun destroy() {
        destroyed=true;foreground=false;channel.setMethodCallHandler(null)
        val futures=jobs.values.toList().map(::close)
        CompletableFuture.allOf(*futures.toTypedArray()).whenComplete{_,_->if(jobs.isEmpty()){io.shutdown();cleanup.shutdown()}}
    }
}
