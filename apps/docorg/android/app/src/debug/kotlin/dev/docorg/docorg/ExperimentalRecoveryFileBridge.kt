package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.net.Uri
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.system.Os
import android.system.OsConstants
import dev.docorg.docorg.storage.ExperimentalRecoveryKitFile
import dev.docorg.docorg.storage.ExperimentalRecoveryKitInput
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Debug generated-wallet candidate. No broad storage permission, caller URI,
 * path, root key, deletion, replacement or provider/cloud durability promise.
 * Choose NEW empty local document before native root authentication/kit bytes.
 */
class ExperimentalRecoveryFileBridge(private val activity:FlutterActivity,
    private val channel:MethodChannel,private val roots:ExperimentalRootKeyBridge,
    private val generatedSaveAdmitted:Boolean=false) {
    private class Reply(private val delegate:MethodChannel.Result):MethodChannel.Result {
        private val done=AtomicBoolean(false)
        private fun once(action:()->Unit){if(done.compareAndSet(false,true))try{action()}catch(_:Exception){/* Retain ownership after lost reply. */}}
        override fun success(result:Any?)=once{delegate.success(result)}
        override fun error(code:String,message:String?,details:Any?)=once{delegate.error(code,message,details)}
        override fun notImplemented()=once{delegate.notImplemented()}
    }
    private class Job(val token:String,val request:Int,val selection:Reply,val readOnly:Boolean) {
        val cancelled=AtomicBoolean(false)
        val notified=AtomicBoolean(false)
        val busy=AtomicBoolean(false)
        val payload=AtomicReference<ByteArray?>()
        val replyBytes=AtomicReference<ByteArray?>()
        val opening=AtomicReference<CancellationSignal?>()
        val owner=AtomicReference<ExperimentalRecoveryKitFile?>()
        val input=AtomicReference<ExperimentalRecoveryKitInput?>()
        @Volatile var uri:Uri?=null
        @Volatile var selected=false
        @Volatile var enrollment:String?=null
        @Volatile var store:ByteArray?=null
        @Volatile var generation:Long?=null
        @Volatile var acquisitionFailure:Exception?=null
        @Volatile var unjoinedDescriptor:ParcelFileDescriptor?=null
        var interruption:CompletableFuture<Exception?>?=null
        var closing:CompletableFuture<Exception?>?=null
    }
    private val main=Handler(Looper.getMainLooper())
    private val io=Executors.newSingleThreadExecutor { Thread(it,"DocSafe recovery file IO") }
    private val cleanup=Executors.newSingleThreadExecutor { Thread(it,"DocSafe recovery file cleanup") }
    private val jobs=ConcurrentHashMap<String,Job>()
    private val requests=ConcurrentHashMap<Int,Job>()
    private val retired=linkedSetOf<String>()
    private var nextRequest=0x7000 // Never reused in this Activity; source picker uses0x5D31/32.
    @Volatile private var foreground=false
    @Volatile private var destroyed=false
    init {channel.setMethodCallHandler(::handle)}
    private fun id(value:String?)=value!=null&&value.matches(Regex("[0-9a-f]{32}"))&&value.any{it!='0'}
    private fun token(call:MethodCall)=call.argument<String>("destination").also{check(id(it))}!!
    private fun remember(token:String){synchronized(retired){retired.add(token);while(retired.size>128)retired.remove(retired.first())}}
    private fun forgotten(token:String)=synchronized(retired){retired.contains(token)}
    private fun active(job:Job,requireScope:Boolean=true) {
        check(!destroyed&&foreground&&!job.cancelled.get()&&jobs[job.token]===job)
        if(requireScope) {
            val enrollment=job.enrollment?:error("Missing native scope")
            val store=job.store?:error("Missing native scope")
            val generation=job.generation?:error("Missing native scope")
            check(roots.acceptsStore(enrollment,store,generation))
        }
    }
    private fun local(uri:Uri) {
        check(uri.scheme=="content"&&uri.authority in setOf(
            "com.android.externalstorage.documents","com.android.providers.downloads.documents"))
        check(DocumentsContract.isDocumentUri(activity,uri))
        @Suppress("DEPRECATION")
        val provider=activity.packageManager.resolveContentProvider(uri.authority!!,0)?:error("Provider unavailable")
        check(provider.applicationInfo.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)!=0)
    }
    private fun closeUnreturned(job:Job,descriptor:ParcelFileDescriptor) {
        try {descriptor.close()}
        catch(error:Exception) {
            // Never guess/retry an uncertain numeric descriptor close.
            job.unjoinedDescriptor=descriptor
            job.acquisitionFailure=IOException("Recovery descriptor needs process reconciliation",error)
            throw job.acquisitionFailure!!
        }
    }
    private inner class Provider(private val job:Job):ExperimentalRecoveryKitFile.Opener,ExperimentalRecoveryKitInput.Opener {
        private fun <T> open(mode:String,build:(ParcelFileDescriptor,String)->T):T {
            active(job)
            val signal=CancellationSignal();job.opening.set(signal)
            var descriptor:ParcelFileDescriptor?=null
            try {
                active(job)
                val uri=job.uri?:error("Missing selected document");local(uri)
                descriptor=activity.contentResolver.openFileDescriptor(uri,mode,signal)?:error("Descriptor unavailable")
                active(job)
                val stat=Os.fstat(descriptor.fileDescriptor)
                check(OsConstants.S_ISREG(stat.st_mode))
                Os.lseek(descriptor.fileDescriptor,0,OsConstants.SEEK_SET)
                val result=build(descriptor,"${stat.st_dev}:${stat.st_ino}")
                descriptor=null // AutoClose stream now owns the exact descriptor.
                return result
            } finally {
                job.opening.compareAndSet(signal,null)
                descriptor?.let{closeUnreturned(job,it)}
            }
        }
        override fun openWriter():ExperimentalRecoveryKitFile.Writer=open("rw") { descriptor,identity ->
            val stream=ParcelFileDescriptor.AutoCloseOutputStream(descriptor)
            object:ExperimentalRecoveryKitFile.Writer {
                override fun identity()=identity
                override fun size()=Os.fstat(stream.fd).st_size
                override fun write(bytes:ByteArray){active(job);stream.write(bytes);active(job)}
                override fun sync(){active(job);stream.fd.sync();active(job)}
                override fun close(){stream.close()}
            }
        }
        override fun openReader():ExperimentalRecoveryKitFile.Reader=open("r") { descriptor,identity ->
            val stream=ParcelFileDescriptor.AutoCloseInputStream(descriptor)
            object:ExperimentalRecoveryKitFile.Reader {
                override fun identity()=identity
                override fun size()=Os.fstat(stream.fd).st_size
                override fun read(bytes:ByteArray,offset:Int,length:Int):Int {active(job);return stream.read(bytes,offset,length)}
                override fun close(){stream.close()}
            }
        }
        override fun interrupt(){job.opening.get()?.cancel()}
    }
    private fun revoke(job:Job) {
        job.cancelled.set(true)
        job.payload.getAndSet(null)?.fill(0)
        job.replyBytes.getAndSet(null)?.fill(0)
        // Unique request IDs make a late system result unable to select a new
        // operation's document. No key/descriptor is allocated by this picker.
        main.post {
            if(job.notified.compareAndSet(false,true))try{channel.invokeMethod("revoked",job.token)}catch(_:Exception){}
            requests.remove(job.request,job)
            try{activity.finishActivity(job.request)}catch(_:Exception){}
            job.selection.error("cancelled","Recovery selection cancelled",null)
        }
    }
    private fun interrupt(job:Job):CompletableFuture<Exception?> {
        revoke(job)
        synchronized(job) {
            job.interruption?.let{return it}
            val result=CompletableFuture<Exception?>();job.interruption=result
            cleanup.execute {
                var failure:Exception?=null
                try{job.opening.get()?.cancel()}catch(error:Exception){failure=error}
                try{job.owner.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                try{job.input.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                // Join queued operations even when the helper had not started.
                val barrier=CompletableFuture<Unit>()
                io.execute{barrier.complete(Unit)};barrier.join()
                try{job.owner.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                try{job.input.get()?.interrupt()}catch(error:Exception){failure=failure?:error}
                failure=failure?:job.acquisitionFailure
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
                var error=failure?:unexpected?.let{IOException("Recovery cleanup failed",it)}
                if(error==null)try{job.owner.get()?.close()}catch(problem:Exception){error=problem}
                if(error==null)try{job.input.get()?.close()}catch(problem:Exception){error=problem}
                if(error==null) {
                    job.uri=null;job.store?.fill(0);job.store=null
                    jobs.remove(job.token,job);remember(job.token)
                }else synchronized(job){job.closing=null}
                result.complete(error)
            }
            return result
        }
    }
    private fun handle(call:MethodCall,delegate:MethodChannel.Result) {
        val reply=Reply(delegate)
        val raw=if(call.method=="saveKit")call.argument<ByteArray>("bytes")else null
        try {
            val token=token(call)
            if(call.method=="interrupt"||call.method=="close") {
                val job=jobs[token]
                if(job==null){remember(token);reply.success(null);return}
                val future=if(call.method=="close")close(job)else interrupt(job)
                future.whenComplete{error,unexpected->main.post{
                    if(error==null&&unexpected==null)reply.success(null)
                    else reply.error("cleanup_required","Recovery file cleanup remains owned",null)
                }};return
            }
            check(!destroyed&&foreground&&Build.VERSION.SDK_INT>=30)
            if(call.method=="chooseKitDestination"||call.method=="chooseKitSource") {
                if(!generatedSaveAdmitted){reply.error("not_admitted","Generated recovery file adapter is not admitted",null);return}
                check(!forgotten(token)&&jobs.isEmpty()&&nextRequest<=0x7fff)
                val readOnly=call.method=="chooseKitSource"
                val job=Job(token,nextRequest++,reply,readOnly);check(jobs.putIfAbsent(token,job)==null)
                requests[job.request]=job
                val intent=Intent(if(readOnly)Intent.ACTION_OPEN_DOCUMENT else Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE);type="text/plain"
                    if(!readOnly)putExtra(Intent.EXTRA_TITLE,"DocSafe test recovery key.txt")
                    putExtra(Intent.EXTRA_LOCAL_ONLY,true) // Also validate local authority on return.
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        if(readOnly)0 else Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                }
                try{activity.startActivityForResult(intent,job.request)}
                catch(_:Exception){requests.remove(job.request);jobs.remove(token,job);remember(token);reply.error("file_unavailable","System file picker unavailable",null)}
                return
            }
            val job=jobs[token]?:error("Unknown recovery file")
            check(generatedSaveAdmitted&&job.selected)
            active(job,false)
            check(job.busy.compareAndSet(false,true))
            var copied:ByteArray?=null
            try {
                if(call.method=="saveKit") {
                    check(!job.readOnly)
                    check(raw!=null&&raw.size==ExperimentalRecoveryKitFile.KIT_BYTES&&job.owner.get()==null)
                    val enrollment=call.argument<String>("enrollment");check(id(enrollment))
                    val store=call.argument<ByteArray>("store")?.copyOf()?:error("Store required");check(store.size==16)
                    val generation=roots.authorizeStore(enrollment!!,store,false)
                    roots.freshPresenceMillis(enrollment,store,generation)
                    job.enrollment=enrollment;job.store=store;job.generation=generation
                    copied=raw.copyOf();job.payload.set(copied)
                    job.owner.set(ExperimentalRecoveryKitFile(Provider(job)){active(job)})
                } else if(call.method=="readKit") {
                    check(job.readOnly&&job.input.get()==null)
                    val enrollment=call.argument<String>("enrollment");check(id(enrollment))
                    val store=call.argument<ByteArray>("store")?.copyOf()?:error("Store required");check(store.size==16)
                    val generation=roots.authorizeStore(enrollment!!,store,false)
                    roots.freshPresenceMillis(enrollment,store,generation)
                    job.enrollment=enrollment;job.store=store;job.generation=generation
                    job.input.set(ExperimentalRecoveryKitInput(Provider(job)){active(job)})
                } else check(call.method=="readKitBack"&&!job.readOnly)
                val payload=copied
                io.execute {
                    var value:ByteArray?=null;var failure:Exception?=null
                    try {
                        active(job)
                        if(call.method=="saveKit")job.owner.get()!!.save(payload!!)
                        else {
                            value=if(call.method=="readKit")job.input.get()?.read()?:error("No selected key")
                                else job.owner.get()?.readback()?:error("No saved key")
                            job.replyBytes.set(value)
                        }
                        active(job)
                    }catch(error:Exception){failure=error}
                    finally{payload?.fill(0);job.payload.compareAndSet(payload,null);job.busy.set(false)}
                    val output=value;val error=failure
                    main.post {
                        try{active(job);if(error!=null)throw error;reply.success(output)}
                        catch(_:Exception){reply.error("file_unavailable","Recovery file operation did not finish",null)}
                        finally{output?.fill(0);job.replyBytes.compareAndSet(output,null)}
                    }
                }
            }catch(error:Exception){copied?.fill(0);job.payload.compareAndSet(copied,null);job.busy.set(false);throw error}
        }catch(_:Exception){reply.error("file_unavailable","Recovery file operation is unavailable",null)}
        finally{raw?.fill(0)} // Always clear our decoded MethodCall secret array.
    }
    fun activityResult(request:Int,result:Int,data:Intent?):Boolean {
        if(request !in 0x7000 until nextRequest)return false
        val job=requests.remove(request)?:return true
        if(job.cancelled.get()||destroyed)return true
        if(result!=Activity.RESULT_OK||data?.data==null) {
            jobs.remove(job.token,job);remember(job.token)
            job.selection.success(mapOf("destination" to job.token,"selected" to false));return true
        }
        job.uri=data.data!!
        io.execute {
            var failure:Exception?=null
            try {
                check(!destroyed&&!job.cancelled.get()&&jobs[job.token]===job)
                local(job.uri!!)
                check(!destroyed&&!job.cancelled.get()&&jobs[job.token]===job)
            }catch(error:Exception){failure=error}
            val error=failure
            main.post {
                if(job.cancelled.get()||destroyed)job.selection.error("cancelled","Recovery selection cancelled",null)
                else if(error!=null)job.selection.error("unsupported_location","Choose a local file location",null)
                else {job.selected=true;job.selection.success(mapOf("destination" to job.token,"selected" to true))}
            }
        }
        return true
    }
    fun resume(){foreground=true}
    fun revokeAll(complete:(Exception?)->Unit) {
        val selected=jobs.values.filter{it.generation!=null}
        selected.forEach(::revoke)
        val futures=selected.map(::close)
        CompletableFuture.allOf(*futures.toTypedArray()).whenComplete{_,unexpected->
            val error=unexpected?.let{IOException("Recovery cleanup failed",it)}?:futures.firstNotNullOfOrNull{it.getNow(null)}
            main.post{complete(error)}
        }
    }
    fun pause(){foreground=false;revokeAll{}}
    fun destroy() {
        destroyed=true;foreground=false;channel.setMethodCallHandler(null)
        val futures=jobs.values.toList().map(::close)
        CompletableFuture.allOf(*futures.toTypedArray()).whenComplete{_,_->
            if(jobs.isEmpty()){io.shutdown();cleanup.shutdown()}
        }
    }
}
