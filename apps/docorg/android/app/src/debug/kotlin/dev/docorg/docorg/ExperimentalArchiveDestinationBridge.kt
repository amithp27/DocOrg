package dev.docorg.docorg

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.system.Os
import android.system.OsConstants
import dev.docorg.docorg.storage.ExperimentalOwnedArchive
import dev.docorg.docorg.storage.ExperimentalArchiveRename
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.nio.file.attribute.PosixFilePermissions
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Debug-only app-owned ciphertext intermediate. No user export/kit admission,
 * key/plaintext arguments, provider URI or caller-supplied filesystem path.
 * File operations and cancellation barriers never run on the UI thread.
 */
class ExperimentalArchiveDestinationBridge(private val activity: FlutterActivity,
    private val channel: MethodChannel, private val roots: ExperimentalRootKeyBridge) {
    private class UnjoinedDirectoryClose(val descriptor:java.io.FileDescriptor,cause:Exception):
        IOException("Archive directory close requires process reconciliation",cause)
    private class Job(val token:String,val archive:String,val enrollment:String,
        val store:ByteArray,val generation:Long) {
        val cancelled=AtomicBoolean(false)
        val released=AtomicBoolean(false)
        val owner=AtomicReference<ExperimentalOwnedArchive?>()
        var interruption:CompletableFuture<Exception?>?=null
        var closing:CompletableFuture<Exception?>?=null
        @Volatile var acquisitionFailure:Exception?=null
    }
    private class Reply(private val delegate:MethodChannel.Result):MethodChannel.Result {
        private val done=AtomicBoolean(false)
        private fun once(action:()->Unit){if(done.compareAndSet(false,true))try{action()}catch(_:Exception){/* Lost reply: retain native ownership/reconciliation. */}}
        override fun success(result:Any?)=once{delegate.success(result)}
        override fun error(code:String,message:String?,details:Any?)=once{delegate.error(code,message,details)}
        override fun notImplemented()=once{delegate.notImplemented()}
    }
    private val jobs=ConcurrentHashMap<String,Job>()
    private data class PublishedRead(val enrollment:String,val store:ByteArray,val generation:Long)
    private val publishedReads=ConcurrentHashMap<String,PublishedRead>()
    private val admission=Any()
    private val retired=linkedSetOf<String>()
    private val io=Executors.newSingleThreadExecutor()
    private val cleanup=Executors.newSingleThreadExecutor()
    private val main=Handler(Looper.getMainLooper())
    @Volatile private var destroyed=false
    init { channel.setMethodCallHandler(::handle) }

    private fun id(value:String?):String {
        require(value!=null && value.matches(Regex("[0-9a-f]{32}")) && value!="0".repeat(32))
        return value
    }
    private fun active(job:Job) {
        check(!destroyed && !job.cancelled.get() && !job.released.get())
        check(roots.acceptsStore(job.enrollment,job.store,job.generation))
    }
    private fun sync(path:Path) {
        // Same Android Os descriptor strategy as StorageProofIo (FileChannel
        // directory opens failed on earlier phone checks). Retain a failed
        // close explicitly; never guess that its numeric fd can be retried.
        val fd=Os.open(path.toString(),OsConstants.O_RDONLY or OsConstants.O_CLOEXEC or OsConstants.O_NOFOLLOW,0)
        var failure:Exception?=null
        try{check(OsConstants.S_ISDIR(Os.fstat(fd).st_mode));Os.fsync(fd)}catch(error:Exception){failure=error}
        try{Os.close(fd)}catch(error:Exception){
            val unjoined=UnjoinedDirectoryClose(fd,error);failure?.let{unjoined.addSuppressed(it)};throw unjoined
        }
        failure?.let{throw IOException("Archive directory flush failed",it)}
    }
    private fun uncertainClose(error:Throwable,depth:Int=0):Boolean {
        if(depth>4)return false
        return error.suppressed.isNotEmpty() || error is UnjoinedDirectoryClose ||
            (error.cause?.let{uncertainClose(it,depth+1)}==true)
    }
    private fun privateDirectory(parent:Path,name:String):Path {
        val path=parent.resolve(name)
        if(!Files.exists(path,LinkOption.NOFOLLOW_LINKS)) {
            try { Files.createDirectory(path,PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));sync(parent) }
            catch(error:java.nio.file.FileAlreadyExistsException) { /* Verify the winner below. */ }
        }
        check(path==path.toRealPath() && Files.isDirectory(path,LinkOption.NOFOLLOW_LINKS))
        check(Files.getPosixFilePermissions(path)==PosixFilePermissions.fromString("rwx------"))
        check(Os.stat(path.toString()).st_uid==android.os.Process.myUid())
        return path
    }
    private fun directory(job:Job):Path {
        val base=activity.noBackupFilesDir.canonicalFile.toPath()
        val parent=privateDirectory(base,"docsafe-archive-candidates")
        val store=job.store.joinToString(""){String.format(java.util.Locale.ROOT,"%02x",it.toInt() and 255)}
        return privateDirectory(parent,store)
    }
    private fun remember(token:String) = synchronized(admission) {
        retired.add(token)
        while(retired.size>128)retired.remove(retired.first())
    }
    private fun notifyRevoked(job:Job) {
        if(job.cancelled.compareAndSet(false,true))main.post{
            try{channel.invokeMethod("revoked",job.token)}catch(_:Exception){/* Native cleanup still joins after engine disposal. */}
        }
    }

    /** Starts close before queueing its barrier; catches an owner installed by
     * a create that raced the first snapshot. Failure retains exact admission.
     */
    private fun interrupt(job:Job,complete:(Exception?)->Unit) {
        notifyRevoked(job)
        var start=false
        val future=synchronized(job){job.interruption ?: CompletableFuture<Exception?>().also{job.interruption=it;start=true}}
        future.thenAccept{error->main.post{complete(error)}}
        if(!start)return
        cleanup.execute {
            var failure:Exception?=null
            try{job.owner.get()?.interrupt()}catch(error:Exception){failure=error}
            io.execute {
                try{job.owner.get()?.interrupt()}catch(error:Exception){if(failure==null)failure=error}
                if(failure==null)failure=job.acquisitionFailure
                if(failure!=null)synchronized(job){if(job.interruption===future)job.interruption=null}
                future.complete(failure)
            }
        }
    }
    private fun closeOwned(job:Job) {
        if(job.released.get())return
        job.acquisitionFailure?.let{throw IOException("Archive acquisition requires process reconciliation",it)}
        val owner=job.owner.get()
        if(owner!=null) {
            if(!owner.publicationAttempted())owner.abort()
            owner.close()
        }
        job.released.set(true);jobs.remove(job.token,job);remember(job.token)
    }
    private fun fullCleanup(job:Job,complete:(Exception?)->Unit) {
        var start=false
        val future=synchronized(job){job.closing ?: CompletableFuture<Exception?>().also{job.closing=it;start=true}}
        future.thenAccept{error->main.post{complete(error)}}
        if(!start)return
        interrupt(job){interruption->
            if(interruption!=null) {
                synchronized(job){if(job.closing===future)job.closing=null};future.complete(interruption)
            } else io.execute {
                var failure:Exception?=null
                try{closeOwned(job)}catch(error:Exception){failure=error}
                if(failure!=null)synchronized(job){if(job.closing===future)job.closing=null}
                future.complete(failure)
            }
        }
    }
    fun revokeAll(complete:(Exception?)->Unit) {
        publishedReads.clear() // Never carry a continuation grant into another root generation.
        val selected=jobs.values.toList()
        selected.forEach(::notifyRevoked)
        if(selected.isEmpty()){complete(null);return}
        var remaining=selected.size;var failure:Exception?=null
        selected.forEach{job->fullCleanup(job){error->
            if(failure==null)failure=error
            remaining--;if(remaining==0)complete(failure)
        }}
    }
    fun pause(){revokeAll{ /* Keep failed jobs/leases for retry; never reset. */ }}
    fun destroy(){
        destroyed=true;channel.setMethodCallHandler(null)
        revokeAll{error->if(error==null){io.shutdown();cleanup.shutdown()}}
    }

    /** One native-only continuation of this generation's verified publication.
     * Long foreground export need not fabricate a new timestamp or reprompt in
     * the middle of ciphertext handoff. Older/consumed grants need actual fresh
     * OS presence. This grants no deletion/plaintext/key or arbitrary path API.
     */
    fun authorizePublishedRead(enrollment:String,store:ByteArray,generation:Long,archive:String) {
        check(!destroyed&&roots.acceptsStore(enrollment,store,generation))
        id(archive)
        val permit=publishedReads.remove(archive)
        if(permit!=null) {
            check(permit.enrollment==enrollment&&java.security.MessageDigest.isEqual(permit.store,store))
            if(permit.generation==generation)return
        }
        roots.freshPresenceMillis(enrollment,store,generation)
    }

    private fun permitPublishedRead(job:Job) {
        active(job)
        while(publishedReads.size>=64)publishedReads.keys.firstOrNull()?.let{publishedReads.remove(it)}
        publishedReads[job.archive]=PublishedRead(job.enrollment,job.store.copyOf(),job.generation)
    }
    private fun details(job:Job)=mapOf("destination" to job.token,"archive" to job.archive)
    private fun error(result:MethodChannel.Result,job:Job?,cleanupFailure:Boolean=false) {
        val uncertain=job?.owner?.get()?.publicationAttempted()==true
        result.error(if(cleanupFailure)"cleanup_required" else if(uncertain)"publication_unknown" else "archive_failure",
            "Archive operation did not complete",job?.let(::details))
    }
    private fun create(call:MethodCall,result:MethodChannel.Result) {
        val token=id(call.argument<String>("destination"))
        val enrollment=id(call.argument<String>("enrollment"))
        val store=call.argument<ByteArray>("store")?.copyOf() ?: throw IOException("Store required")
        require(store.size==16 && store.any{it.toInt()!=0})
        val generation=roots.authorizeStore(enrollment,store,false)
        roots.freshPresenceMillis(enrollment,store,generation)
        val job=Job(token,UUID.randomUUID().toString().replace("-",""),enrollment,store,generation)
        synchronized(admission) {
            check(!destroyed && token !in retired && jobs.size<4 && jobs.putIfAbsent(token,job)==null)
        }
        io.execute {
            try {
                active(job)
                val owner=ExperimentalOwnedArchive.acquire(directory(job),job.archive,::sync,{},{active(job)},ExperimentalArchiveRename::publish)
                job.owner.set(owner) // Record before fallible begin/late revocation.
                active(job);owner.begin();active(job)
                main.post {
                    try{active(job);result.success(details(job))}
                    catch(_:Exception){fullCleanup(job){failure->error(result,job,failure!=null)}}
                }
            }catch(failure:Exception){
                if(job.owner.get()==null && uncertainClose(failure))job.acquisitionFailure=failure
                fullCleanup(job){cleanupFailure->error(result,job,cleanupFailure!=null)}
            }
        }
    }
    private fun handle(call:MethodCall,rawResult:MethodChannel.Result) {
        val result=Reply(rawResult)
        if(Build.VERSION.SDK_INT<30){result.error("unsupported","Android API30 archive scope required",null);return}
        try {
            if(call.method=="create"){create(call,result);return}
            if(call.method !in setOf("append","seal","openRead","read","closeRead","publish","interrupt","abort","release")) {
                result.notImplemented();return
            }
            val token=id(call.argument<String>("destination"))
            val job=jobs[token]
            if(job==null) {
                if(call.method in setOf("interrupt","abort","release","closeRead")) {
                    // No deletion authority: no owner exists. Remember an early
                    // cancellation so a late create cannot allocate this ID.
                    if(call.method=="interrupt")remember(token)
                    result.success(null)
                }else error(result,null)
                return
            }
            if(call.method=="interrupt"){interrupt(job){failure->if(failure==null)result.success(null)else error(result,job,true)};return}
            val bytes=if(call.method=="append")call.argument<ByteArray>("bytes")?.also{require(it.isNotEmpty() && it.size<=65536)}?.copyOf() else null
            if(call.method=="append")require(bytes!=null)
            io.execute {
                try {
                    val cleanupCall=call.method in setOf("abort","release","closeRead")
                    if(job.released.get() && cleanupCall){main.post{result.success(null)};return@execute}
                    if(!cleanupCall)active(job)
                    val owner=job.owner.get() ?: throw IOException("Archive creation pending")
                    if(call.method in setOf("abort","release"))job.acquisitionFailure?.let{throw IOException("Archive cleanup requires process reconciliation",it)}
                    val value:Any?=when(call.method) {
                        "append"->{owner.append(bytes!!);null}
                        "seal"->{owner.seal();null}
                        "openRead"->{owner.openReadback();null}
                        "read"->owner.read()
                        "closeRead"->{owner.closeReadback();null}
                        "publish"->{owner.publish{active(job)};permitPublishedRead(job);null}
                        "abort"->{owner.abort();null}
                        "release"->{owner.close();job.released.set(true);jobs.remove(job.token,job);remember(job.token);null}
                        else->throw IOException("Unsupported archive operation")
                    }
                    if(!cleanupCall)active(job)
                    main.post {
                        try{if(!cleanupCall)active(job);result.success(value)}
                        catch(_:Exception){error(result,job)}
                    }
                }catch(failure:Exception){
                    if(uncertainClose(failure))job.acquisitionFailure=failure
                    main.post{error(result,job,job.acquisitionFailure!=null || call.method in setOf("abort","release","closeRead"))}
                }
            }
        }catch(_:Exception){error(result,null)}
    }
}
