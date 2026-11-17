package dev.docorg.docorg

import android.content.pm.ApplicationInfo
import android.net.Uri
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.system.Os
import android.system.OsConstants
import dev.docorg.docorg.storage.ExperimentalRecoveryKitFile
import dev.docorg.docorg.storage.ExperimentalRecoveryKitInput
import dev.docorg.docorg.storage.ExperimentalPlaintextDocumentFile
import android.app.Activity
import java.io.Closeable
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Trusted local system-document capability, debug only. URI never crosses the
 * Dart boundary. Constructor/validation allocate no descriptor. Owning helper
 * must wipe/interrupt/close transferred handles and join its queue BEFORE release.
 * No truncate/delete/persistable grant/provider-cloud durability claim.
 */
class ExperimentalLocalDocumentCapability private constructor(
    private val activity:Activity,private var uri:Uri?,
    private val checkScope:()->Unit):ExperimentalRecoveryKitFile.Opener,ExperimentalRecoveryKitInput.Opener {
    companion object {
        fun validate(activity:Activity,uri:Uri) {
            check(uri.scheme=="content"&&uri.authority in setOf(
                "com.android.externalstorage.documents","com.android.providers.downloads.documents"))
            check(DocumentsContract.isDocumentUri(activity,uri))
            @Suppress("DEPRECATION")
            val provider=activity.packageManager.resolveContentProvider(uri.authority!!,0)?:error("Provider unavailable")
            check(provider.applicationInfo.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP)!=0)
        }
        fun selected(activity:Activity,uri:Uri,checkScope:()->Unit):ExperimentalLocalDocumentCapability {
            validate(activity,uri)
            return ExperimentalLocalDocumentCapability(activity,uri,checkScope)
        }
    }
    private val revoked=AtomicBoolean(false)
    private val opening=AtomicReference<CancellationSignal?>()
    private val failure=AtomicReference<IOException?>()
    private val unknown=AtomicReference<ParcelFileDescriptor?>()
    private val handles=ConcurrentHashMap.newKeySet<Held>()
    val acquisitionFailure:Exception? get()=failure.get()
    private fun active() {
        check(!revoked.get());failure.get()?.let{throw it};checkScope()
    }
    /** Display-only provider metadata, never a reconstructed filesystem path.
     * Run on an owning bridge's joined IO queue, under its busy barrier. */
    fun describeSelection():Map<String,String?> {
        active()
        val selected=uri?:error("Selected document released")
        validate(activity,selected)
        val provider=activity.packageManager.resolveContentProvider(selected.authority!!,0)?:error("Provider unavailable")
        fun display(value:String):String {
            val result=buildString { value.forEach { ch ->
                val n=ch.code
                if(n<32||n in 127..159||n in 0x2028..0x202e||n in 0x2066..0x2069)
                    append("\\u"+n.toString(16).padStart(4,'0')) else append(ch)
            } }
            check(result.isNotEmpty()&&result.length<=4096)
            return result
        }
        val label=display(activity.packageManager.getApplicationLabel(provider.applicationInfo).toString())
        val identifier=display(DocumentsContract.getDocumentId(selected))
        var name:String?=null
        val signal=CancellationSignal();check(opening.compareAndSet(null,signal))
        try {
            try {
                val cursor=activity.contentResolver.query(selected,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null,signal)
                if(cursor!=null) {
                    val held=Held(cursor);handles.add(held)
                    try {
                        active()
                        val column=cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if(column>=0&&cursor.moveToFirst()&&!cursor.isNull(column))name=display(cursor.getString(column))
                    }finally{held.close()}
                }
            }catch(_:Exception){failure.get()?.let{throw it};active()}
        }finally{opening.compareAndSet(signal,null)}
        active()
        return mapOf("provider" to label,"identifier" to identifier,"name" to name)
    }
    private fun closeUnreturned(descriptor:ParcelFileDescriptor) {
        try{descriptor.close()}
        catch(error:Exception) {
            unknown.compareAndSet(null,descriptor)
            failure.compareAndSet(null,IOException("Document descriptor needs process reconciliation",error))
            throw failure.get()!!
        }
    }
    private inner class Held(val stream:Closeable) {
        private var closed=false
        private var error:IOException?=null
        @Synchronized fun close() {
            error?.let{throw it};if(closed)return
            try{stream.close();closed=true;handles.remove(this)}
            catch(problem:Exception) {
                error=IOException("Document stream close needs reconciliation",problem)
                failure.compareAndSet(null,error)
                throw error!! // Never call this uncertain raw close again.
            }
        }
    }
    private fun <T> open(mode:String,build:(ParcelFileDescriptor,String)->T):T {
        active();val signal=CancellationSignal();check(opening.compareAndSet(null,signal))
        var descriptor:ParcelFileDescriptor?=null
        try {
            active();val selected=uri?:error("Selected document released");validate(activity,selected)
            descriptor=activity.contentResolver.openFileDescriptor(selected,mode,signal)?:error("Descriptor unavailable")
            active();val stat=Os.fstat(descriptor.fileDescriptor)
            check(OsConstants.S_ISREG(stat.st_mode));Os.lseek(descriptor.fileDescriptor,0,OsConstants.SEEK_SET)
            val result=build(descriptor,"${stat.st_dev}:${stat.st_ino}")
            descriptor=null // Registered Held now owns this exact descriptor.
            return result
        } finally {
            opening.compareAndSet(signal,null);descriptor?.let(::closeUnreturned)
        }
    }
    override fun openWriter():ExperimentalRecoveryKitFile.Writer=open("rw") { descriptor,identity ->
        val stream=ParcelFileDescriptor.AutoCloseOutputStream(descriptor)
        val held=Held(stream);handles.add(held)
        object:ExperimentalRecoveryKitFile.Writer {
            override fun identity()=identity
            override fun size()=Os.fstat(stream.fd).st_size
            override fun write(bytes:ByteArray){active();stream.write(bytes);active()}
            override fun sync(){active();stream.fd.sync();active()}
            override fun close(){held.close()}
        }
    }
    override fun openReader():ExperimentalRecoveryKitFile.Reader=open("r") { descriptor,identity ->
        val stream=ParcelFileDescriptor.AutoCloseInputStream(descriptor)
        val held=Held(stream);handles.add(held)
        object:ExperimentalRecoveryKitFile.Reader {
            override fun identity()=identity
            override fun size()=Os.fstat(stream.fd).st_size
            override fun read(bytes:ByteArray,offset:Int,length:Int):Int {active();return stream.read(bytes,offset,length)}
            override fun close(){held.close()}
        }
    }
    /** Purpose adapter only: same selected local URI, nontruncating opens and
     * exact retained descriptor owners. Original helper enforces new/empty,
     * length/identity, bounded IO and independent structural readback. No
     * chooser, permission grant, overwrite or successful-copy receipt here. */
    fun originalOpener():ExperimentalPlaintextDocumentFile.Opener =
        object:ExperimentalPlaintextDocumentFile.Opener {
            override fun openWriter():ExperimentalPlaintextDocumentFile.Writer {
                val held=this@ExperimentalLocalDocumentCapability.openWriter()
                return object:ExperimentalPlaintextDocumentFile.Writer {
                    override fun identity()=held.identity()
                    override fun size()=held.size()
                    override fun write(bytes:ByteArray)=held.write(bytes)
                    override fun sync()=held.sync()
                    override fun close()=held.close()
                }
            }
            override fun openReader():ExperimentalPlaintextDocumentFile.Reader {
                val held=this@ExperimentalLocalDocumentCapability.openReader()
                return object:ExperimentalPlaintextDocumentFile.Reader {
                    override fun identity()=held.identity()
                    override fun size()=held.size()
                    override fun read(bytes:ByteArray,offset:Int,length:Int)=held.read(bytes,offset,length)
                    override fun close()=held.close()
                }
            }
            override fun interrupt()=this@ExperimentalLocalDocumentCapability.interrupt()
        }
    /** Signal before joining worker IO; helper closes/wipes its transferred IO. */
    override fun interrupt(){revoked.set(true);opening.get()?.cancel();failure.get()?.let{throw it}}
    fun release() {
        interrupt();check(opening.get()==null&&handles.isEmpty()&&unknown.get()==null)
        uri=null
    }
}
