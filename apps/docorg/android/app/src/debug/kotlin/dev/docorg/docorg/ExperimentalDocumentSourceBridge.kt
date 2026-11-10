package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.InputStream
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
    private class Source(val id:String,val uri:Uri) {
        val cancelled=AtomicBoolean(false)
        val opened=AtomicBoolean(false)
        val signal=CancellationSignal()
        val input=AtomicReference<InputStream?>()
        var enrollment:String?=null;var store:ByteArray?=null;var rootGeneration:Long?=null
        var read=0L
    }
    private val sources=ConcurrentHashMap<String,Source>()
    private val io=Executors.newSingleThreadExecutor()
    private val cleanup=Executors.newSingleThreadExecutor()
    private val busy=AtomicBoolean(false)
    private var picker:MethodChannel.Result?=null
    private var awaitingSystemPicker=false
    private var pickerEpoch=0L
    @Volatile private var destroyed=false
    init { channel.setMethodCallHandler(::handle) }
    private fun closeSource(source:Source) {
        source.cancelled.set(true)
        try { source.signal.cancel() } finally {
            val input=source.input.get()
            input?.close() // Preserve ownership if close throws; explicit retry remains possible.
            source.input.compareAndSet(input,null)
        }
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
            try{closeSource(source);sources.remove(source.id,source)}catch(error:Exception){failure=error}
            // Join the owned IO worker after closing/cancelling provider input.
            io.execute {activity.runOnUiThread {complete?.invoke(failure)}}
        }
    }
    fun revokeReaders(){for(source in sources.values)if(source.opened.get())cancel(source)}
    fun pause()=revokeReaders()
    fun destroy(){
        if(destroyed)return;destroyed=true;pickerEpoch++
        picker?.error("cancelled","Selection owner closed",null);picker=null
        val owned=sources.values.toList();sources.clear()
        for(source in owned)source.cancelled.set(true)
        channel.setMethodCallHandler(null)
        cleanup.execute {
            for(source in owned)try{closeSource(source)}catch(_:Exception){}
            // All earlier cancellation jobs have now queued their IO barriers.
            io.shutdown();cleanup.shutdown()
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
            pickerEpoch++;picker?.error("cancelled","Selection cancelled",null);picker=null;result.success(null);return
        }
        if(!ADMITTED){result.error("not_admitted","Real document intake awaits device/security admission",null);return}
        if(destroyed){result.error("cancelled","Source owner closed",null);return}
        if(call.method=="select") {
            if(picker!=null || awaitingSystemPicker || sources.size>=2){result.error("busy","A source operation is active",null);return}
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
                        try{
                            check(descriptor.declaredLength<=MAX)
                            source.input.set(descriptor.createInputStream()) // Owns descriptor, including sub-file offsets.
                        }catch(error:Exception){descriptor.close();throw error}
                        active(source)
                    }
                    "read"->{
                        check(source.opened.get())
                        val buffer=ByteArray(65536)
                        try{
                            val count=source.input.get()?.read(buffer) ?: error("Reader closed")
                            active(source)
                            if(count>=0){check(count>0);source.read+=count;check(source.read<=MAX);value=buffer.copyOf(count)}
                        }finally{buffer.fill(0)}
                    }
                    else->error("Unknown source method")
                }
            }catch(error:Exception){failure=error;source.cancelled.set(true)}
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
        sources[source.id]=source
        io.execute {
            var name="Document";var size:Long?=null;var failure:Exception?=null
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
            }catch(error:Exception){failure=error;sources.remove(source.id,source);try{closeSource(source)}catch(_:Exception){}}
            activity.runOnUiThread {
                if(destroyed)return@runOnUiThread // destroy already resolved picker and owns cleanup.
                if(epoch!=pickerEpoch) {
                    cancel(source) // cancelled selection may have been inside metadata IO.
                    return@runOnUiThread // cancelSelection already resolved its result.
                }
                picker=null
                if(failure!=null)result.error("source_unavailable","Source metadata unavailable",null)
                else result.success(mapOf("source" to source.id,"name" to name,"sizeHint" to size))
            }
        }
        return true
    }
}
