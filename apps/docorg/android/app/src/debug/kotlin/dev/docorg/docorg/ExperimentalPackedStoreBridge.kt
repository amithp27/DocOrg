package dev.docorg.docorg

import android.os.Build
import android.os.Handler
import android.os.Looper
import dev.docorg.docorg.storage.ExperimentalCiphertextPack
import dev.docorg.docorg.storage.ExperimentalPackedLayoutOwner
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.InputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.nio.file.StandardOpenOption
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Default-OFF encrypted transport. Core authenticates DSER2/layout/head/closure;
 * native authenticates no MAC and never receives Root/plaintext. No compaction RPC.
 * One retained opening globally bounds resources and survives Activity replacement.
 */
class ExperimentalPackedStoreBridge(private val activity:FlutterActivity,
    private val channel:MethodChannel,private val root:ExperimentalRootKeyBridge,
    private val admitted:Boolean=false) {
    private class Job(val handle:String,val enrollment:String,val store:ByteArray,val generation:Long,val fresh:Boolean) {
        val revoked=AtomicBoolean(false)
        val busy=AtomicBoolean(false)
        var lease:ExperimentalStorageCoordinator.Lease?=null
        var acquireUncertain=false
        var controls:ExperimentalStorageCoordinator.Lease.UntrustedPackedControls?=null
        var session:ExperimentalPackedLayoutOwner.PackedSession?=null
        var reader:InputStream?=null
        var readBytes=0L
        var spoolPath:Path?=null
        var spoolOutput:FileChannel?=null
        var spoolInput:InputStream?=null
        var spoolObject:String?=null
        var spoolBytes=0L
        var spoolSequence=0L
        var installFinished=false
        var installUncertain=false
    }
    companion object { private val retained=AtomicReference<ExperimentalPackedStoreBridge?>() }
    private val main=Handler(Looper.getMainLooper())
    private val io=Executors.newSingleThreadExecutor{Thread(it,"DocSafe packed ciphertext IO")}
    private val instance=UUID.randomUUID().toString().replace("-","")
    private var serial=0L
    @Volatile private var slot:Job?=null
    @Volatile private var foreground=false
    @Volatile private var destroyed=false
    init{channel.setMethodCallHandler(::handle)}
    private fun id(value:String?):String {check(value!=null&&value.matches(Regex("[0-9a-f]{32}"))&&value.any{it!='0'});return value}
    private fun bytes(value:Any?,maximum:Int,exact:Int?=null):ByteArray {
        val copy=when(value){
            is ByteArray->{check(value.size<=maximum);value.copyOf()}
            is ByteBuffer->{val view=value.asReadOnlyBuffer();check(view.remaining()<=maximum);ByteArray(view.remaining()).also{view.get(it)}}
            else->error("Ciphertext byte packet required")
        }
        check(exact==null||copy.size==exact);return copy
    }
    private fun integer(value:Any?):Long {check(value is Int||value is Long);return (value as Number).toLong()}
    private fun hex(value:ByteArray)=value.joinToString(""){"%02x".format(it.toInt() and 255)}
    private fun current(job:Job) {
        check(!destroyed&&foreground&&!job.revoked.get()&&slot===job&&retained.get()===this)
        check(root.acceptsStore(job.enrollment,job.store,job.generation))
        check(root.authorizeStore(job.enrollment,job.store,job.fresh)==job.generation)
    }
    private fun session(job:Job):ExperimentalPackedLayoutOwner.PackedSession {current(job);return job.session?:error("Core admission required")}
    private fun revoke(job:Job) {
        job.revoked.set(true);job.session?.revoke();job.lease?.requestCancellation()
        main.post{try{channel.invokeMethod("revoked",job.handle)}catch(_:Exception){}}
    }
    private fun closeExact(job:Job) {
        // Clear ONLY joined handles. Ciphertext spool files are retained unless an
        // explicit successful-install ACK named this exact input before revocation.
        job.reader?.close();job.reader=null
        job.spoolInput?.close();job.spoolInput=null
        job.spoolOutput?.close();job.spoolOutput=null
        job.session?.close();job.session=null
        job.lease?.close();job.lease=null
        check(!job.acquireUncertain){"Native acquire outcome unknown; preserve opening"}
        if(slot===job){slot=null;retained.compareAndSet(this,null)}
    }
    private fun closeJob(job:Job,complete:(Exception?)->Unit) {
        revoke(job)
        io.execute {
            var error:Exception?=null
            try{closeExact(job)}catch(failure:Exception){error=failure}
            main.post{complete(error);if(destroyed&&slot==null)io.shutdown()}
        }
    }
    private fun handle(call:MethodCall,result:MethodChannel.Result) {
        try {
            if(call.method=="close") {
                val handle=call.argument<String>("handle")?:error("Exact opening required")
                val owner=retained.get();val job=owner?.slot
                if(owner==null||job==null){
                    check(handle.matches(Regex("[0-9a-f]{32}:[1-9][0-9]{0,15}")))
                    // No live retained owner means ONLY this issuer can prove
                    // consumption. A foreign unissued handle may still allocate
                    // on another live bridge; never fabricate its cleanup ACK.
                    check(handle.startsWith(instance+":"))
                    val claimed=handle.substringAfter(":").toLong();check(claimed<=serial+1)
                    if(claimed==serial+1)serial=claimed // Fence a delayed own open without nonce history.
                    result.success(null);return
                }
                check(job.handle==handle)
                owner.closeJob(job){error->if(error==null)result.success(null)else result.error("cleanup_required","Exact packed owner retained",null)};return
            }
            check(admitted&&!destroyed&&foreground&&Build.VERSION.SDK_INT>=26)
            if(call.method=="describe") {
                check(retained.get()==null&&slot==null&&serial<9007199254740990L)
                result.success(mapOf("instance" to instance,"serial" to serial+1));return
            }
            if(call.method=="openControls") {
                check(slot==null&&retained.get()==null)
                val expected=integer(call.argument<Any>("serial"))
                check(call.argument<String>("instance")==instance&&expected==serial+1&&expected<=9007199254740990L)
                val enrollment=id(call.argument<String>("enrollment"));val store=bytes(call.argument<Any>("store"),16,16)
                check(store.any{it.toInt()!=0});val fresh=call.argument<Boolean>("freshUnpublishedTarget")?:false
                val generation=root.authorizeStore(enrollment,store,fresh)
                serial=expected // Never reused, including failed/lost openings. No nonce-history collection.
                val job=Job("$instance:$serial",enrollment,store,generation,fresh)
                check(retained.compareAndSet(null,this));slot=job // BEFORE acquire/IO.
                run(job,call,result);return
            }
            val job=slot?:error("No packed opening");check(call.argument<String>("handle")==job.handle)
            run(job,call,result)
        }catch(_:Exception){result.error("packed_unavailable","Packed ciphertext operation unavailable",null)}
    }
    private fun run(job:Job,call:MethodCall,result:MethodChannel.Result) {
        check(job.busy.compareAndSet(false,true))
        io.execute {
            var value:Any?=null;var error:Exception?=null
            try {
                current(job)
                value=when(call.method) {
                    "openControls"->{
                        val path=activity.noBackupFilesDir.canonicalFile.toPath().resolve("docsafe-enrolled-store-"+hex(job.store))
                        check(Files.isDirectory(path,LinkOption.NOFOLLOW_LINKS)&&path==path.toRealPath()&&Files.isRegularFile(path.resolve("coordinator.lock"),LinkOption.NOFOLLOW_LINKS))
                        job.acquireUncertain=true
                        job.lease=ExperimentalStorageCoordinator.acquire(path){directory->FileChannel.open(directory,StandardOpenOption.READ).use{it.force(true)}}
                        job.acquireUncertain=false
                        val controls=job.lease!!.readUntrustedPackedControls{current(job)};job.controls=controls
                        mapOf("handle" to job.handle,"head" to controls.head(),"layout" to controls.layout())
                    }
                    "admit"->{
                        check(job.session==null&&job.reader==null&&job.spoolPath==null)
                        val layout=bytes(call.argument<Any>("layout"),ExperimentalPackedLayoutOwner.MAX_LAYOUT_BYTES)
                        val head=bytes(call.argument<Any>("head"),129,129)
                        val opened=job.controls?:error("Missing controls")
                        check(layout.contentEquals(opened.layout())&&head.contentEquals(opened.head()))
                        val actual=job.lease!!.readUntrustedPackedControls{current(job)}
                        check(layout.contentEquals(actual.layout())&&head.contentEquals(actual.head()))
                        val packed=call.argument<List<Map<String,Any>>>("packs")?:error("Descriptor packet required")
                        check(packed.isNotEmpty()&&packed.size<=16)
                        val descriptors=packed.map{descriptor->
                            ExperimentalCiphertextPack.Descriptor(hex(job.store),id(descriptor["generation"] as? String),
                                integer(descriptor["length"]),bytes(descriptor["sha256"],32,32))
                        }
                        val owner=ExperimentalPackedLayoutOwner.PackedSession(job.lease!!,{current(job)})
                        job.session=owner // BEFORE validation IO, including failed validation.
                        owner.start(ExperimentalPackedLayoutOwner.CoreLayout(hex(job.store),layout,head,descriptors));null
                    }
                    "head"->session(job).logicalHead()
                    "openRead"->{check(job.reader==null&&job.spoolPath==null);job.readBytes=0;job.reader=session(job).readObject(id(call.argument<String>("object")));null}
                    "read"->{
                        session(job);val input=job.reader?:error("Read owner required");val packet=ByteArray(65536);val n=input.read(packet)
                        check(n>=-1&&n!=0);if(n<0)null else {job.readBytes+=n;check(job.readBytes<=ExperimentalCiphertextPack.MAX_OBJECT_BYTES);packet.copyOf(n)}
                    }
                    "closeRead"->{job.reader?.close();job.reader=null;null}
                    "beginInstall"->{
                        session(job);check(job.spoolPath==null&&job.reader==null)
                        val objectId=id(call.argument<String>("object"));check(++job.spoolSequence<=100000)
                        val spoolRoot=activity.cacheDir.canonicalFile.toPath()
                        job.spoolPath=spoolRoot.resolve("docsafe-packed-${instance}-${serial}-${job.spoolSequence}.ciphertext")
                        job.spoolObject=objectId;job.spoolBytes=0;job.installFinished=false;job.installUncertain=false
                        job.spoolOutput=FileChannel.open(job.spoolPath,StandardOpenOption.CREATE_NEW,StandardOpenOption.WRITE,LinkOption.NOFOLLOW_LINKS);null
                    }
                    "writeInstall"->{
                        session(job);val packet=bytes(call.argument<Any>("bytes"),65536);check(packet.isNotEmpty()&&!job.installFinished&&!job.installUncertain)
                        check(job.spoolBytes<=ExperimentalCiphertextPack.MAX_OBJECT_BYTES-packet.size)
                        val output=job.spoolOutput?:error("Spool writer required");val buffer=ByteBuffer.wrap(packet)
                        while(buffer.hasRemaining()){current(job);check(output.write(buffer)>0)};job.spoolBytes+=packet.size;null
                    }
                    "finishInstall"->{
                        val owner=session(job);check(!job.installFinished&&!job.installUncertain)
                        val output=job.spoolOutput?:error("Spool writer required");output.force(true);output.close();job.spoolOutput=null
                        job.installUncertain=true // A lost/failing install ACK never authorizes input deletion/retry.
                        job.spoolInput=Files.newInputStream(job.spoolPath!!,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS)
                        owner.installObject(job.spoolObject!!,job.spoolInput!!,{})
                        job.spoolInput!!.close();job.spoolInput=null;job.installFinished=true;job.installUncertain=false;null
                    }
                    "ackInstall"->{
                        session(job);check(job.installFinished&&!job.installUncertain&&job.spoolInput==null&&job.spoolOutput==null)
                        Files.delete(job.spoolPath!!);job.spoolPath=null;job.spoolObject=null;job.installFinished=false;null
                    }
                    "commit"->{
                        check(job.reader==null&&job.spoolPath==null)
                        session(job).commitHead(bytes(call.argument<Any>("expected"),129,129),bytes(call.argument<Any>("next"),129,129),{});null
                    }
                    else->error("Unknown packed transport operation")
                }
                current(job)
            }catch(failure:Exception){error=failure}
            val output=value;val failed=error
            main.post {
                try{current(job);if(failed!=null)throw failed;result.success(output)}
                catch(_:Exception){result.error(if(call.method=="commit")"commit_uncertain" else "packed_unavailable","Packed operation did not deliver",null)}
                finally{job.busy.set(false)}
            }
        }
    }
    fun resume(){if(!destroyed)foreground=true}
    fun revokeAll(complete:(Exception?)->Unit){val job=slot;if(job==null)complete(null)else closeJob(job,complete)}
    fun pause(){foreground=false;revokeAll{}}
    fun destroy(){destroyed=true;foreground=false;channel.setMethodCallHandler(null);revokeAll{};if(slot==null)io.shutdown()}
}
