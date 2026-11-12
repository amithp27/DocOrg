package dev.docorg.docorg

import android.os.Handler
import android.os.Looper
import android.system.Os
import dev.docorg.docorg.view.ExperimentalPrivateViewBuffer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/** Debug-only key-free private-view adapter. One bounded original/decoder/frame,
 * authenticated enrollment/store generation and <=30s native presence window.
 * No filenames, URLs, external intents or plaintext filesystem staging.
 */
class ExperimentalPrivateViewBridge(private val activity:FlutterActivity,
    private val channel:MethodChannel,private val roots:ExperimentalRootKeyBridge) {
    var entryOnlySession = false
    private class Stage(val id:String,val enrollment:String,val store:ByteArray,val generation:Long,
        val buffer:ExperimentalPrivateViewBuffer) {
        var revoked=false; var busy=false
        var renderer:PrivateRendererOwner?=null
        var frame:PrivateRendererOwner.Frame?=null
        var offset=0L
        var closing=false
        val waiters=mutableListOf<(Exception?)->Unit>()
    }
    private val main=Handler(Looper.getMainLooper())
    private var stage:Stage?=null
    fun hasOwnedView():Boolean = stage != null
    private var destroyed=false
    private val expiry=Runnable { revokeAll {} }
    init { channel.setMethodCallHandler(::handle) }
    private fun token(call:MethodCall):String {
        val token=call.argument<String>("view") ?: error("View required")
        require(token.matches(Regex("[0-9a-f]{32}")));return token
    }
    private fun current(call:MethodCall):Stage {
        val active=stage ?: error("Private view unavailable")
        check(!destroyed && !active.revoked && token(call)==active.id)
        roots.freshPresenceMillis(active.enrollment,active.store,active.generation)
        return active
    }
    private fun handle(call:MethodCall,result:MethodChannel.Result) {
        if(call.method=="close") {
            val id=try{token(call)}catch(_:Exception){result.error("view_unavailable","Invalid view",null);return}
            val owned=stage
            if(owned==null || owned.id!=id){result.success(null);return}
            close(owned){error->if(error==null)result.success(null)else result.error("view_cleanup_pending","Private view cleanup pending",null)}
            return
        }
        try {
            if(call.method=="create") {
                check(!destroyed && stage==null)
                val enrollment=call.argument<String>("enrollment") ?: error("Enrollment required")
                require(enrollment.matches(Regex("[0-9a-f]{32}")))
                val store=call.argument<ByteArray>("store")?.copyOf() ?: error("Store required")
                val generation=roots.authorizeStore(enrollment,store,false)
                val remaining=roots.freshPresenceMillis(enrollment,store,generation)
                val buffer=ExperimentalPrivateViewBuffer(-1)
                val owned=Stage(UUID.randomUUID().toString().replace("-",""),enrollment,store,generation,buffer)
                stage=owned;if(!entryOnlySession)main.postDelayed(expiry,remaining)
                result.success(mapOf("view" to owned.id,"remainingMillis" to remaining));return
            }
            val owned=current(call)
            check(!owned.busy)
            when(call.method) {
                "append" -> {
                    val bytes=call.argument<ByteArray>("bytes") ?: error("Chunk required")
                    try { owned.buffer.append(bytes);current(call);result.success(null) } finally { bytes.fill(0) }
                }
                "seal" -> { owned.buffer.seal();current(call);result.success(null) }
                "render" -> render(owned,call,result)
                "readFrame" -> {
                    val frame=owned.frame ?: error("Frame required")
                    val total=frame.width.toLong()*frame.height*4
                    if(owned.offset==total){result.success(null);return}
                    val bytes=ByteArray(minOf(65536L,total-owned.offset).toInt())
                    try {
                        val count=Os.pread(frame.pixels.fileDescriptor,bytes,0,bytes.size,owned.offset)
                        check(count==bytes.size);owned.offset+=count
                        current(call);result.success(bytes)
                    } finally { bytes.fill(0) }
                }
                else -> result.notImplemented()
            }
        } catch(_:Exception) {
            val owned=stage
            if(owned==null)result.error("view_unavailable","Private view unavailable",null)
            else close(owned){cleanup->result.error(if(cleanup==null)"view_unavailable" else "view_cleanup_pending","Private view unavailable",null)}
        }
    }
    private fun render(owned:Stage,call:MethodCall,result:MethodChannel.Result) {
        val kind=call.argument<String>("kind") ?: error("Type required")
        val page=call.argument<Int>("page") ?: error("Page required")
        owned.busy=true
        fun start(error:Exception?) {
            try {
                if(error!=null)throw error
                current(call);owned.renderer=null;owned.frame=null;owned.offset=0
                val input=owned.buffer.duplicateForRender()
                try {
                    val renderer=PrivateRendererOwner(activity);owned.renderer=renderer
                    renderer.render(input,owned.buffer.size(),kind,page) { frame,failure ->
                        owned.busy=false
                        try {
                            if(failure!=null)throw failure
                            current(call);check(frame!=null)
                            owned.frame=frame
                            result.success(mapOf("width" to frame.width,"height" to frame.height,"pages" to frame.pages,"page" to frame.page))
                        } catch(_:Exception) {
                            frame?.close()
                            close(owned){cleanup->result.error(if(cleanup==null)"view_unavailable" else "view_cleanup_pending","Private view unavailable",null)}
                        }
                    }
                } finally { if(!owned.revoked)owned.buffer.releaseReader(input) }
            } catch(_:Exception) {
                owned.busy=false
                close(owned){cleanup->result.error(if(cleanup==null)"view_unavailable" else "view_cleanup_pending","Private view unavailable",null)}
            }
        }
        val previous=owned.renderer
        if(previous==null)start(null)else previous.close(::start)
    }
    private fun close(owned:Stage,complete:(Exception?)->Unit) {
        owned.revoked=true;owned.buffer.revoke();owned.waiters.add(complete)
        if(owned.closing)return
        owned.closing=true
        if(!destroyed)channel.invokeMethod("revoked",owned.id)
        fun finished(error:Exception?) {
            var failure=error
            if(failure==null) {
                try{owned.buffer.close();owned.frame=null;owned.renderer=null}catch(cleanup:Exception){failure=cleanup}
            }
            if(failure==null && stage===owned){stage=null;main.removeCallbacks(expiry)}
            owned.closing=false
            val callbacks=owned.waiters.toList();owned.waiters.clear();callbacks.forEach{it(failure)}
        }
        val renderer=owned.renderer
        if(renderer==null)finished(null) else renderer.close(::finished)
    }
    fun revokeAll(complete:(Exception?)->Unit) {
        if(Looper.myLooper()!=Looper.getMainLooper()){main.post{revokeAll(complete)};return}
        val owned=stage
        if(owned==null)complete(null)else close(owned,complete)
    }
    fun destroy() { destroyed=true;channel.setMethodCallHandler(null);revokeAll{} }
}
