package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.Os
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import dev.docorg.docorg.view.ExperimentalPrivateViewBuffer
import dev.docorg.docorg.source.ExperimentalCaptureJpeg
import dev.docorg.docorg.source.ExperimentalCapturedInput
import android.content.res.AssetFileDescriptor
import dev.docorg.docorg.source.ExperimentalGeneratedSource
import dev.docorg.docorg.source.ExperimentalSourceInput
import dev.docorg.docorg.source.ExperimentalSourceLength
import dev.docorg.docorg.source.ExperimentalDetachedSourceCleanup
import dev.docorg.docorg.source.ExperimentalAndroidSourceMetadata
import dev.docorg.docorg.source.ExperimentalSourceMetadata
import dev.docorg.docorg.storage.ExperimentalJoinedInvalidation
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Source adapter candidate. Real picker is deliberately NOT admitted/enabled.
 * Native holds content URIs; Dart gets only bounded metadata and opaque tokens.
 * No source is copied to plaintext cache or deleted by this adapter.
 */
class ExperimentalDocumentSourceBridge(private val activity: FlutterActivity,private val channel: MethodChannel,
    private val roots: ExperimentalRootKeyBridge) {
    companion object { const val REQUEST=0x5D31; const val CAPTURE_REQUEST=0x5D32; private const val ADMITTED=false; private const val MAX=262144000L
        // Explicit debug wallet pilot only. Default/release admission is unchanged.
        private val INPUT_ENABLED get() = ADMITTED || BuildConfig.DOCSAFE_SOURCE_PILOT
        private val detached=ExperimentalDetachedSourceCleanup()
    }
    private class Source(val id:String,val uri:Uri?,val generated:ExperimentalGeneratedSource?=null,
        val capture:ParcelFileDescriptor?=null,val syntheticCapture:Boolean=false) {
        val cancelled=AtomicBoolean(false)
        val opened=AtomicBoolean(false)
        val signal=CancellationSignal()
        val input=ExperimentalSourceInput()
        val metadata=ExperimentalSourceMetadata.Owner()
        val descriptor=AtomicReference<AssetFileDescriptor?>()
        var length:ExperimentalSourceLength?=null
        var enrollment:String?=null;var store:ByteArray?=null;var rootGeneration:Long?=null
    }
    private val sources=ConcurrentHashMap<String,Source>()
    private val ownership=Any()
    private val io=Executors.newSingleThreadExecutor()
    private val cleanup=Executors.newSingleThreadExecutor()
    private val busy=AtomicBoolean(false)
    private var picker:MethodChannel.Result?=null
    private var pickerSource:Source?=null
    private var awaitingSystemPicker=false
    private var awaitingCapture=false
    private var captureTicket:String?=null
    private var pickerEpoch=0L
    @Volatile private var destroyed=false
    init { channel.setMethodCallHandler(::handle) }
    private fun closeSource(source:Source) {
        source.cancelled.set(true)
        var failure:Exception?=null
        try { source.signal.cancel() } catch(error:Exception) { failure=error }
        try {
            source.input.close() // Retain the owned reference if close fails.
            source.descriptor.set(null) // The input owns and closes its descriptor.
        } catch(error:Exception) { if(failure==null)failure=error }
        try { source.metadata.close() } catch(error:Exception) { if(failure==null)failure=error }
        if(source.input.get()==null) {
            try { source.generated?.close() } catch(error:Exception) { if(failure==null)failure=error }
            try { source.capture?.close() } catch(error:Exception) { if(failure==null)failure=error }
        }
        if(failure!=null)throw failure
    }
    private fun active(source:Source) {
        check(!source.cancelled.get() && !destroyed && !detached.hasPending())
        if(source.opened.get())check(roots.acceptsStore(source.enrollment!!,source.store!!,source.rootGeneration!!))
    }
    private fun token(call:MethodCall):String {
        val value=call.argument<String>("source") ?: error("Source token required")
        check(value.matches(Regex("[0-9a-f]{32}")));return value
    }
    private fun cancel(source:Source,complete:((Exception?)->Unit)?=null) {
        source.cancelled.set(true)
        cleanup.execute {
            var failure:Exception?=null
            try{closeSource(source)}catch(error:Exception){failure=error}
            // Retry AFTER in-flight open/read returns: an input may have been
            // allocated after the early cancellation attempt saw null.
            io.execute {
                try{closeSource(source);check(source.metadata.released())}catch(error:Exception){if(failure==null)failure=error}
                if(failure==null)sources.remove(source.id,source)
                val error=failure
                activity.runOnUiThread {complete?.invoke(error)}
            }
        }
    }
    fun revokeReaders(complete:((Exception?)->Unit)?=null) {
        val selected=sources.values.filter{it.opened.get() || it.cancelled.get()}
        val groups=selected.map { source -> ExperimentalJoinedInvalidation.Group { done ->
            cancel(source){done.complete(it)}
        }}
        ExperimentalJoinedInvalidation.join(groups){error->complete?.invoke(error)}
    }
    fun pause()=revokeReaders()
    /** Expiry/device lock also retires unopened capture/picker drafts. */
    private fun cancelSelection(complete:(Exception?)->Unit) {
        pickerEpoch++;picker?.error("cancelled","Selection cancelled",null);picker=null
        val pendingSource=pickerSource
        val ticket=captureTicket
        if(ticket!=null){try{activity.finishActivity(CAPTURE_REQUEST)}catch(_:Exception){}}
        awaitingCapture=false
        fun afterCapture(cameraError:Exception?) {
            if(cameraError!=null){complete(cameraError);return}
            if(captureTicket==ticket)captureTicket=null
            if(pendingSource==null){complete(null);return}
            cancel(pendingSource){error->
                if(error==null && pickerSource===pendingSource)pickerSource=null
                complete(error)
            }
        }
        if(ticket==null)afterCapture(null)else ExperimentalCaptureActivity.cancelPending(ticket,::afterCapture)
    }
    fun revokeAllSources(complete:((Exception?)->Unit)?=null) {
        cancelSelection { selectionError ->
            val groups=sources.values.map { source -> ExperimentalJoinedInvalidation.Group { done ->
                cancel(source){done.complete(it)}
            }}
            ExperimentalJoinedInvalidation.join(groups){error->complete?.invoke(selectionError?:error)}
        }
    }
    fun destroy(){
        val owned=synchronized(ownership) {
            if(destroyed)return
            destroyed=true
            sources.values.toList() // Failed owners stay reachable for retry.
        }
        pickerEpoch++
        captureTicket?.let{ticket->
            try{activity.finishActivity(CAPTURE_REQUEST)}catch(_:Exception){}
        };awaitingCapture=false
        picker?.error("cancelled","Selection owner closed",null);picker=null
        for(source in owned)source.cancelled.set(true)
        channel.setMethodCallHandler(null)
        detached.retain(this, ExperimentalJoinedInvalidation.Group { done ->
            // Retry snapshots are taken after the previous joined batch; no
            // late opens can escape the existing cancel -> IO barrier.
            val groups=sources.values.map { source -> ExperimentalJoinedInvalidation.Group { closed ->
                cancel(source){closed.complete(it)}
            }}.toMutableList()
            captureTicket?.let { ticket -> groups.add(ExperimentalJoinedInvalidation.Group { closed ->
                ExperimentalCaptureActivity.cancelPending(ticket){error->
                    if(error==null && captureTicket==ticket)captureTicket=null
                    closed.complete(error)
                }
            }) }
            groups.add(ExperimentalJoinedInvalidation.Group { drained ->
                // Even an empty source map can have a generated allocation or
                // late open in flight. Join both queues before retiring them.
                cleanup.execute { io.execute { activity.runOnUiThread {drained.complete(null)} } }
            })
            ExperimentalJoinedInvalidation.join(groups){error->
                if(error!=null)done.complete(error)
                else if(sources.isNotEmpty() || captureTicket!=null)done.complete(java.io.IOException("Detached source cleanup pending"))
                else {io.shutdown();cleanup.shutdown();done.complete(null)}
            }
        })
        detached.retry { /* Failure remains process-owned; new intake retries it. */ }
    }
    private fun createGeneratedImage(result:MethodChannel.Result) {
        if(picker!=null || captureTicket!=null || sources.size>=2 || !busy.compareAndSet(false,true)){result.error("busy","Source admission occupied",null);return}
        io.execute {
            var buffer:ExperimentalPrivateViewBuffer?=null;var transfer:ParcelFileDescriptor?=null
            var created:Source?=null;var failure:Exception?=null;var length=0L
            try {
                val bitmap=Bitmap.createBitmap(720,480,Bitmap.Config.ARGB_8888)
                val bytes=java.io.ByteArrayOutputStream()
                try {
                    bitmap.eraseColor(Color.WHITE)
                    Canvas(bitmap).apply {
                        drawRect(24f,24f,696f,456f,Paint().apply{color=Color.rgb(241,203,127)})
                        drawText("Fictional camera sample",60f,120f,Paint().apply{color=Color.BLACK;textSize=36f;isAntiAlias=true})
                    }
                    check(bitmap.compress(Bitmap.CompressFormat.JPEG,95,bytes))
                } finally { bitmap.recycle() }
                val jpeg=bytes.toByteArray();bytes.reset();bytes.close()
                val stage=ExperimentalPrivateViewBuffer(-1);buffer=stage
                try { ExperimentalCaptureJpeg.stage(java.nio.ByteBuffer.wrap(jpeg),0){chunk->check(!destroyed);stage.append(chunk)} }
                finally { jpeg.fill(0) }
                stage.seal();length=stage.size()
                val loan=stage.duplicateForRender()
                try{transfer=ParcelFileDescriptor.dup(loan.fileDescriptor)}finally{stage.releaseReader(loan)}
                stage.close();buffer=null
                val source=Source(UUID.randomUUID().toString().replace("-",""),null,capture=transfer,syntheticCapture=true)
                synchronized(ownership){check(!destroyed && sources.size<2);sources[source.id]=source;created=source;transfer=null}
            }catch(error:Exception){failure=error}
            finally {
                try{buffer?.close();transfer?.close()}catch(cleanup:Exception){failure=cleanup}
            }
            busy.set(false)
            activity.runOnUiThread {
                val source=created
                if(failure!=null || source==null || destroyed || source.cancelled.get()) {
                    if(source!=null)cancel(source)
                    result.error("source_unavailable","Generated camera source unavailable",null)
                } else result.success(mapOf("source" to source.id,"name" to "Generated camera image.jpg","sizeHint" to length,"mediaType" to "image/jpeg"))
            }
        }
    }
    private fun createGenerated(call:MethodCall,result:MethodChannel.Result) {
        val raw=call.argument<Number>("bytes")
        val length=raw?.toLong()
        if(raw==null || length==null || raw.toDouble()!=length.toDouble() || length !in 1..ExperimentalGeneratedSource.MAX_BYTES) {
            result.error("invalid_request","Generated source length rejected",null);return
        }
        if(picker!=null || captureTicket!=null || sources.size>=2 || !busy.compareAndSet(false,true)) {
            result.error("busy","Source admission occupied",null);return
        }
        io.execute {
            var fixture:ExperimentalGeneratedSource?=null;var source:Source?=null
            var failure:Exception?=null
            try {
                val generated=ExperimentalGeneratedSource.create(activity.noBackupFilesDir.canonicalFile.toPath(),length){!destroyed}
                fixture=generated
                val created=Source(UUID.randomUUID().toString().replace("-",""),Uri.fromFile(generated.file().toFile()),generated)
                synchronized(ownership) {
                    check(!destroyed && sources.size<2)
                    sources[created.id]=created;source=created
                }
            } catch(error:Exception) {
                failure=error
                try{fixture?.close()}catch(cleanup:Exception){error.addSuppressed(cleanup)}
            }
            busy.set(false)
            val selected=source;val error=failure
            activity.runOnUiThread {
                if(error!=null)result.error("source_unavailable","Generated source creation failed",null)
                else if(destroyed || selected==null || selected.cancelled.get())result.error("cancelled","Generated source revoked",null)
                else result.success(mapOf("source" to selected.id,"name" to "Generated native document","sizeHint" to length))
            }
        }
    }
    private fun handle(call:MethodCall,result:MethodChannel.Result) {
        val admission=call.method in setOf("select","capture","createGenerated","createGeneratedImage")
        if(admission && destroyed){result.error("cancelled","Source owner closed",null);return}
        if(admission && (INPUT_ENABLED || call.method.startsWith("createGenerated"))) {
            if(detached.hasPending()) {
                detached.retry { error -> activity.runOnUiThread {
                    if(error!=null || detached.hasPending())result.error("source_cleanup_failed","Previous document input cleanup pending",null)
                    else if(destroyed)result.error("cancelled","Source owner closed",null)
                    else handle(call,result) // Exact old owners joined before admission.
                }}
                return
            }
            if(!detached.admit(this)){result.error("source_cleanup_failed","Previous document input owner still active",null);return}
        }
        if(call.method=="close") {
            val id=try{token(call)}catch(_:Exception){result.error("invalid_request","Invalid source token",null);return}
            val source=sources[id]
            if(source==null){result.success(null);return}
            cancel(source){error->if(error==null)result.success(null)else result.error("source_cleanup_failed","Reader release failed",null)}
            return
        }
        if(call.method=="cancelSelection") {
            cancelSelection { error ->
                if(error==null)result.success(null)
                else result.error("source_cleanup_failed","Selection release pending",null)
            }
            return
        }
        if(destroyed){result.error("cancelled","Source owner closed",null);return}
        if(Build.VERSION.SDK_INT<26){result.error("unsupported","Source candidate requires Android API26",null);return}
        if(call.method=="createGenerated") {createGenerated(call,result);return}
        if(call.method=="createGeneratedImage") {createGeneratedImage(result);return}
        if(call.method=="capture") {
            if(!INPUT_ENABLED){result.error("not_admitted","Camera intake awaits device/security admission",null);return}
            if(picker!=null || pickerSource!=null || awaitingSystemPicker || awaitingCapture || captureTicket!=null || sources.size>=2){result.error("busy","A source operation is active",null);return}
            picker=result;pickerEpoch++;awaitingCapture=true
            try {
                val ticket=ExperimentalCaptureActivity.reserve();captureTicket=ticket
                activity.startActivityForResult(Intent(activity,ExperimentalCaptureActivity::class.java).putExtra("docsafe.capture.ticket",ticket),CAPTURE_REQUEST)
            }catch(_:Exception){
                val ticket=captureTicket
                picker=null;awaitingCapture=false
                if(ticket==null)result.error("source_unavailable","Capture unavailable",null)
                else ExperimentalCaptureActivity.cancelPending(ticket){error->
                    if(error==null)captureTicket=null
                    result.error("source_unavailable","Capture unavailable",null)
                }
            }
            return
        }
        if(call.method=="select") {
            if(!INPUT_ENABLED){result.error("not_admitted","Real document intake awaits device/security admission",null);return}
            if(picker!=null || pickerSource!=null || awaitingSystemPicker || awaitingCapture || captureTicket!=null || sources.size>=2){result.error("busy","A source operation is active",null);return}
            picker=result;pickerEpoch++;awaitingSystemPicker=true
            val intent=Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE);type="*/*"
                putExtra(Intent.EXTRA_MIME_TYPES,arrayOf("application/pdf","image/jpeg","image/png"))
                putExtra(Intent.EXTRA_LOCAL_ONLY,true) // Provider hint; not a network guarantee.
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            try{activity.startActivityForResult(intent,REQUEST)}catch(_:Exception){picker=null;awaitingSystemPicker=false;result.error("source_unavailable","System picker unavailable",null)}
            return
        }
        val source=try{sources[token(call)] ?: error("Unknown source")}catch(_:Exception){result.error("source_closed","Unknown source",null);return}
        if(!INPUT_ENABLED && source.generated==null && !source.syntheticCapture){result.error("not_admitted","Real source reader not admitted",null);return}
        if(!busy.compareAndSet(false,true)){result.error("busy","Source IO active",null);return}
        io.execute {
            var value:Any?=null;var failure:Exception?=null
            try{
                active(source)
                when(call.method) {
                    "open"->{
                        check(!source.opened.get())
                        val enrollment=call.argument<String>("enrollment") ?: error("Enrollment required")
                        val store=call.argument<ByteArray>("store") ?: error("Store required")
                        val generation=roots.authorizeStore(enrollment,store,false)
                        source.enrollment=enrollment;source.store=store.copyOf();source.rootGeneration=generation
                        source.opened.set(true);active(source)
                        val descriptor=if(source.capture!=null) {
                            ExperimentalCapturedInput.open(source.capture)
                        } else activity.contentResolver.openAssetFileDescriptor(source.uri ?: error("Source missing"),"r",source.signal) ?: error("No document input")
                        var transferred=false
                        try{
                            val declared=descriptor.declaredLength
                            check(declared>=-1 && declared<=MAX)
                            val stat=descriptor.parcelFileDescriptor.statSize
                            val expected=if(declared>=0)declared else if(descriptor.startOffset==0L && stat>=0)stat else null
                            check(expected==null || expected<=MAX)
                            source.length=ExperimentalSourceLength(MAX,expected ?: -1L)
                            val input=descriptor.createInputStream() // Owns descriptor, including sub-file offsets.
                            source.descriptor.set(descriptor);transferred=true
                            source.input.install(input)
                        }catch(error:Exception){if(!transferred)descriptor.close();throw error}
                        active(source)
                    }
                    "read"->{
                        check(source.opened.get())
                        val buffer=ByteArray(65536)
                        try{
                            val count=source.input.get()?.read(buffer) ?: error("Reader closed")
                            active(source)
                            if(count>=0) {
                                source.length!!.accept(count)
                                value=buffer.copyOf(count)
                            } else {
                                source.descriptor.get()?.parcelFileDescriptor?.checkError()
                                source.length!!.finish()
                            }
                        }finally{buffer.fill(0)}
                    }
                    else->error("Unknown source method")
                }
            }catch(error:Exception){
                failure=error;source.cancelled.set(true)
                try{closeSource(source)}catch(cleanup:Exception){error.addSuppressed(cleanup)}
            }
            busy.set(false)
            val error=failure;val reply=value
            activity.runOnUiThread {
                try{
                    if(error!=null)result.error("source_unavailable","Source read rejected",null)
                    else if(source.cancelled.get() || destroyed || (source.opened.get() && !roots.acceptsStore(source.enrollment!!,source.store!!,source.rootGeneration!!)))
                        result.error("cancelled","Source result revoked",null)
                    else result.success(reply)
                }finally{if(reply is ByteArray)reply.fill(0)}
            }
        }
    }
    fun activityResult(request:Int,code:Int,data:Intent?):Boolean {
        if(request==CAPTURE_REQUEST) {
            awaitingCapture=false
            val result=picker;val epoch=pickerEpoch;val ticket=captureTicket
            val returnedTicket=data?.getStringExtra("docsafe.capture.ticket")
            val size=data?.getLongExtra("docsafe.capture.bytes",-1) ?: -1
            fun current()=!destroyed && !detached.hasPending() && result!=null && picker===result && epoch==pickerEpoch && INPUT_ENABLED && sources.size<2
            fun afterCapture(descriptor:ParcelFileDescriptor?,error:Exception?) {
                // claimPending checks current after joining and before transfer;
                // no asynchronous gap exists between claim and adoption below.
                if(destroyed || result==null || epoch!=pickerEpoch)return
                picker=null
                if(error==null && captureTicket==ticket)captureTicket=null
                if(error!=null){result.error("source_cleanup_failed","Capture cleanup pending",null);return}
                if(code!=Activity.RESULT_OK){result.success(null);return}
                var source:Source?=null
                try {
                    check(descriptor!=null && INPUT_ENABLED && sources.size<2)
                    val owned=Source(UUID.randomUUID().toString().replace("-",""),null,capture=descriptor)
                    source=owned
                    synchronized(ownership){check(!destroyed && sources.size<2);sources[owned.id]=owned}
                    check(size in 1..ExperimentalPrivateViewBuffer.MAX_BYTES && descriptor.statSize==size)
                    check((Os.fcntlInt(descriptor.fileDescriptor,1034,0) and 15)==15)
                    result.success(mapOf("source" to owned.id,"name" to "Captured photo.jpg","sizeHint" to size,"mediaType" to "image/jpeg"))
                }catch(_:Exception){
                    val retained=source
                    if(retained!=null)cancel(retained){cleanup->
                        result.error(if(cleanup==null)"source_unavailable" else "source_cleanup_failed","Captured source unavailable",null)
                    }else result.error("source_unavailable","Captured source unavailable",null)
                }
            }
            if(ticket==null)afterCapture(null,java.io.IOException("Capture reservation unavailable"))
            else if(code==Activity.RESULT_OK && returnedTicket==ticket && current())
                ExperimentalCaptureActivity.claimPending(ticket,size,::current,::afterCapture)
            else ExperimentalCaptureActivity.cancelPending(ticket){error->
                afterCapture(null,error ?: if(code==Activity.RESULT_OK)java.io.IOException("Capture result unavailable")else null)
            }
            return true
        }
        if(request!=REQUEST)return false
        awaitingSystemPicker=false
        if(destroyed)return true
        val result=picker ?: return true
        if(code!=Activity.RESULT_OK){picker=null;result.success(null);return true}
        val uri=data?.data
        if(uri==null || uri.scheme!="content" || data?.clipData?.itemCount?.let{it!=1}==true){picker=null;result.error("source_unavailable","Unsupported selection",null);return true}
        val epoch=pickerEpoch
        val source=Source(UUID.randomUUID().toString().replace("-",""),uri)
        sources[source.id]=source;pickerSource=source
        io.execute {
            var name="Document";var size:Long?=null;var failure:Exception?=null
            var mediaType:String?=null
            var released=false
            try{
                // Do not add an uncancellable getType binder call to this
                // joined IO queue. Unsupported provider projections fail closed.
                val metadata=ExperimentalAndroidSourceMetadata.read(activity.contentResolver,uri,source.signal,source.metadata,MAX) {
                    active(source)
                }
                name=metadata.name;size=metadata.sizeHint;mediaType=metadata.mediaType
            }catch(error:Exception){
                failure=error
                try{closeSource(source);check(source.metadata.released());sources.remove(source.id,source);released=true}catch(cleanup:Exception){error.addSuppressed(cleanup)}
            }
            activity.runOnUiThread {
                if(destroyed)return@runOnUiThread // destroy already resolved picker and owns cleanup.
                if(epoch!=pickerEpoch) {
                    return@runOnUiThread // cancelSelection already owns/joined this source.
                }
                picker=null
                if(pickerSource===source && (failure==null || released))pickerSource=null
                if(failure!=null)result.error("source_unavailable","Source metadata unavailable",null)
                else result.success(mapOf("source" to source.id,"name" to name,"sizeHint" to size,"mediaType" to mediaType))
            }
        }
        return true
    }
}
