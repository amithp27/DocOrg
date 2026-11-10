package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.os.Build
import android.content.res.AssetFileDescriptor
import dev.docorg.docorg.source.ExperimentalGeneratedSource
import dev.docorg.docorg.source.ExperimentalSourceInput
import dev.docorg.docorg.source.ExperimentalSourceLength
import android.provider.OpenableColumns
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
    companion object { const val REQUEST=0x5D31; private const val ADMITTED=false; private const val MAX=262144000L }
    private class Source(val id:String,val uri:Uri,val generated:ExperimentalGeneratedSource?=null) {
        val cancelled=AtomicBoolean(false)
        val opened=AtomicBoolean(false)
        val signal=CancellationSignal()
        val input=ExperimentalSourceInput()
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
        if(source.input.get()==null) {
            try { source.generated?.close() } catch(error:Exception) { if(failure==null)failure=error }
        }
        if(failure!=null)throw failure
    }
    private fun active(source:Source) {
        check(!source.cancelled.get() && !destroyed)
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
                try{closeSource(source)}catch(error:Exception){if(failure==null)failure=error}
                if(failure==null)sources.remove(source.id,source)
                val error=failure
                activity.runOnUiThread {complete?.invoke(error)}
            }
        }
    }
    fun revokeReaders(){for(source in sources.values)if(source.opened.get())cancel(source)}
    fun pause()=revokeReaders()
    fun destroy(){
        val owned=synchronized(ownership) {
            if(destroyed)return
            destroyed=true
            val selected=sources.values.toList();sources.clear();selected
        }
        pickerEpoch++
        picker?.error("cancelled","Selection owner closed",null);picker=null
        for(source in owned)source.cancelled.set(true)
        channel.setMethodCallHandler(null)
        cleanup.execute {
            for(source in owned)try{closeSource(source)}catch(_:Exception){}
            io.execute {
                for(source in owned)try{closeSource(source)}catch(_:Exception){}
                io.shutdown();cleanup.shutdown()
            }
        }
    }
    private fun createGenerated(call:MethodCall,result:MethodChannel.Result) {
        val raw=call.argument<Number>("bytes")
        val length=raw?.toLong()
        if(raw==null || length==null || raw.toDouble()!=length.toDouble() || length !in 1..ExperimentalGeneratedSource.MAX_BYTES) {
            result.error("invalid_request","Generated source length rejected",null);return
        }
        if(sources.size>=2 || !busy.compareAndSet(false,true)) {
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
        if(call.method=="close") {
            val id=try{token(call)}catch(_:Exception){result.error("invalid_request","Invalid source token",null);return}
            val source=sources[id]
            if(source==null){result.success(null);return}
            cancel(source){error->if(error==null)result.success(null)else result.error("source_cleanup_failed","Reader release failed",null)}
            return
        }
        if(call.method=="cancelSelection") {
            pickerEpoch++;picker?.error("cancelled","Selection cancelled",null);picker=null
            val pendingSource=pickerSource
            if(pendingSource==null){result.success(null);return}
            cancel(pendingSource){error->
                if(error==null){if(pickerSource===pendingSource)pickerSource=null;result.success(null)}
                else result.error("source_cleanup_failed","Selection release failed",null)
            }
            return
        }
        if(destroyed){result.error("cancelled","Source owner closed",null);return}
        if(Build.VERSION.SDK_INT<26){result.error("unsupported","Source candidate requires Android API26",null);return}
        if(call.method=="createGenerated") {createGenerated(call,result);return}
        if(call.method=="select") {
            if(!ADMITTED){result.error("not_admitted","Real document intake awaits device/security admission",null);return}
            if(picker!=null || pickerSource!=null || awaitingSystemPicker || sources.size>=2){result.error("busy","A source operation is active",null);return}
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
        if(!ADMITTED && source.generated==null){result.error("not_admitted","Real source reader not admitted",null);return}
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
                        val descriptor=activity.contentResolver.openAssetFileDescriptor(source.uri,"r",source.signal) ?: error("No document input")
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
            var released=false
            try{
                active(source)
                activity.contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE),null,null,null,source.signal)?.use{cursor->
                    if(cursor.moveToFirst()){
                        val label=cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if(label>=0 && !cursor.isNull(label))name=cursor.getString(label)
                        val length=cursor.getColumnIndex(OpenableColumns.SIZE)
                        if(length>=0 && !cursor.isNull(length))size=cursor.getLong(length)
                    }
                }
                if(name.isBlank() || name.length>240 || name.toByteArray(Charsets.UTF_8).size>480 || name.any{it.code<32 || it.code==127})name="Document"
                check(size==null || size!! in 0..MAX)
            }catch(error:Exception){
                failure=error
                try{closeSource(source);sources.remove(source.id,source);released=true}catch(cleanup:Exception){error.addSuppressed(cleanup)}
            }
            activity.runOnUiThread {
                if(destroyed)return@runOnUiThread // destroy already resolved picker and owns cleanup.
                if(epoch!=pickerEpoch) {
                    return@runOnUiThread // cancelSelection already owns/joined this source.
                }
                picker=null
                if(pickerSource===source && (failure==null || released))pickerSource=null
                if(failure!=null)result.error("source_unavailable","Source metadata unavailable",null)
                else result.success(mapOf("source" to source.id,"name" to name,"sizeHint" to size))
            }
        }
        return true
    }
}
