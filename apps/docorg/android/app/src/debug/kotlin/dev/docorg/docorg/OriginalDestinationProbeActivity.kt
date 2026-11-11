package dev.docorg.docorg

import android.app.Activity
import android.content.Intent
import android.content.ActivityNotFoundException
import android.database.Cursor
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.DocumentsContract
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import dev.docorg.docorg.storage.ExperimentalPlaintextDocumentFile
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/** Emulator-only generated provider/helper proof. Never opens a wallet, key or
 * real source. Fixed public bytes only; it does NOT test hardware presence or
 * admit the default-off original bridge. No arbitrary URI/path intent inputs.
 */
class OriginalDestinationProbeActivity:Activity() {
    companion object {
        private const val REQUEST=0x5F10
        private const val BYTES=131079L
        private val held=AtomicReference<Run?>()
    }
    private lateinit var status:TextView
    private var run:Run?=null
    @Volatile private var foreground=false
    @Volatile private var destroyed=false
    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        status=TextView(this).apply{textSize=18f;text="Generated destination component test. Public pattern bytes only; no wallet or hardware authentication."}
        val layout=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;setPadding(24,32,24,24);addView(status)}
        val allowed=Build.VERSION.SDK_INT==35&&Build.HARDWARE in setOf("ranchu","goldfish")&&intent.getBooleanExtra("runGenerated",false)
        layout.addView(Button(this).apply{
            text="Create generated destination";isEnabled=allowed
            setOnClickListener {
                if(!this@OriginalDestinationProbeActivity.foreground||destroyed||run!=null)return@setOnClickListener
                val next=Run(this@OriginalDestinationProbeActivity)
                if(!held.compareAndSet(null,next)){status.text="INCONCLUSIVE: earlier cleanup is retained";return@setOnClickListener}
                run=next
                val picker=Intent(Intent.ACTION_CREATE_DOCUMENT).apply{
                    addCategory(Intent.CATEGORY_OPENABLE);type="application/octet-stream"
                    putExtra(Intent.EXTRA_LOCAL_ONLY,true);putExtra(Intent.EXTRA_TITLE,next.name)
                }
                try{startActivityForResult(picker,REQUEST)}
                catch(_:ActivityNotFoundException){next.noPickerAvailable()}
                catch(_:Exception){next.cancel()} // Ambiguous launch stays owned.
            }
        })
        if(!allowed)status.text="INCONCLUSIVE: requires the owned generated API35 emulator test; no operation performed"
        setContentView(layout)
    }
    private fun report(message:String){runOnUiThread{if(!destroyed)status.text=message}}
    override fun onResume(){super.onResume();foreground=true;run?.startIfSelected()}
    override fun onPause(){foreground=false;run?.let{if(it.started.get())it.cancel()};super.onPause()}
    override fun onActivityResult(request:Int,result:Int,data:Intent?) {
        super.onActivityResult(request,result,data)
        if(request!=REQUEST)return
        // Framework may deliver the pending result to a recreated Activity.
        // Route into the exact retained owner before considering cancellation.
        val selected=run?:held.get()?:return
        selected.selectionResult(result,data?.data)
        if(run!==selected)report("INCONCLUSIVE: earlier picker result retained; no write or deletion resumed")
    }
    override fun onDestroy(){destroyed=true;foreground=false;try{finishActivity(REQUEST)}catch(_:Exception){};run?.cancel();super.onDestroy()}

    private class Run(private val activity:OriginalDestinationProbeActivity) {
        val name="docsafe-generated-original-${UUID.randomUUID()}.bin"
        val uri=AtomicReference<Uri?>()
        val started=AtomicBoolean(false)
        private val cancelled=AtomicBoolean(false)
        private val finished=AtomicBoolean(false)
        private val cancellation=AtomicBoolean(false)
        private val selectionPending=AtomicBoolean(true)
        private val selectionSettled=AtomicBoolean(false)
        private val permit=AtomicBoolean(true)
        private val capability=AtomicReference<ExperimentalLocalDocumentCapability?>()
        private val file=AtomicReference<ExperimentalPlaintextDocumentFile?>()
        private val reader=AtomicReference<ExperimentalPlaintextDocumentFile.Reader?>()
        private val cursor=AtomicReference<Cursor?>()
        private val cursorFailure=AtomicReference<Exception?>()
        @Volatile private var stage="selection"
        @Volatile private var failureCode:String?=null
        private val io=Executors.newSingleThreadExecutor()
        private val cleanup=Executors.newSingleThreadExecutor()
        private fun active() {
            check(!cancelled.get()&&!finished.get()&&permit.get()&&held.get()===this&&activity.foreground&&!activity.destroyed)
        }
        private fun selected():ExperimentalLocalDocumentCapability {
            active();check(capability.get()==null)
            val owner=ExperimentalLocalDocumentCapability.selected(activity,uri.get()?:error("Selection required")){active()}
            capability.set(owner);active();return owner
        }
        private fun closeCursor() {
            cursorFailure.get()?.let{throw it}
            cursor.get()?.let {
                try{it.close();cursor.compareAndSet(it,null)}
                catch(error:Exception){cursorFailure.set(error);throw error}
            }
        }
        private fun closeCurrent() {
            var failure:Exception?=null
            fun attempt(action:()->Unit){try{action()}catch(error:Exception){failure=failure?:error}}
            attempt{file.get()?.let{it.close();file.compareAndSet(it,null)}}
            attempt{reader.get()?.let{it.close();reader.compareAndSet(it,null)}}
            attempt{closeCursor()}
            attempt{capability.get()?.let{it.release();capability.compareAndSet(it,null)}}
            failure?.let{throw it}
        }
        fun noPickerAvailable() {
            synchronized(this) {
                selectionPending.set(false) // ActivityNotFound: no foreign launch.
                selectionSettled.set(true)
            }
            cancel()
        }
        fun selectionResult(result:Int,selected:Uri?) {
            synchronized(this) {
                if(!selectionSettled.compareAndSet(false,true))return
                // Install BEFORE clearing pending. Cleanup must not observe a
                // settled successful selection without its exact URI owner.
                if(result==RESULT_OK&&selected!=null)uri.set(selected)
                selectionPending.set(false)
            }
            if(cancelled.get()||activity.destroyed||result!=RESULT_OK||selected==null)cancel()
            else if(activity.foreground)startIfSelected()
        }
        fun startIfSelected() {
            if(uri.get()==null||!started.compareAndSet(false,true)||cancelled.get())return
            io.execute {
                try{perform()}
                catch(error:Exception){failureCode="$stage/${error.javaClass.simpleName}";cancel()}
            }
        }
        private fun verifyUnchanged() {
            val cap=selected();val input=cap.originalOpener().openReader();reader.set(input);active()
            val bytes=ByteArray(65536);var total=0L
            try {
                check(input.size()==BYTES)
                while(true){active();val count=input.read(bytes,0,bytes.size);if(count<0)break
                    check(count in 1..bytes.size&&total+count<=BYTES)
                    for(i in 0 until count)check(bytes[i].toInt()==7)
                    total+=count;bytes.fill(0)
                }
                check(total==BYTES)
            }finally{bytes.fill(0);closeCurrent()}
        }
        private fun perform() {
            active()
            // Match the unique filename selected by this generated create flow;
            // never clean up a different user/provider-returned display name.
            ExperimentalLocalDocumentCapability.validate(activity,uri.get()!!)
            stage="query"
            val names=activity.contentResolver.query(uri.get()!!,arrayOf(OpenableColumns.DISPLAY_NAME,DocumentsContract.Document.COLUMN_FLAGS),null,null,null)?:error("Name query unavailable")
            cursor.set(names)
            try {
                active();check(names.moveToFirst()&&names.getString(0)==name)
                check(names.getInt(1) and DocumentsContract.Document.FLAG_SUPPORTS_DELETE!=0)
                check(!names.moveToNext())
            } finally {closeCursor()}
            stage="create"
            val cap=selected()
            val target=ExperimentalPlaintextDocumentFile(cap.originalOpener(),BYTES){active()};file.set(target)
            target.begin()
            val chunk=ByteArray(65536){7}
            try {target.append(chunk);target.append(chunk);val last=ByteArray(7){7};try{target.append(last)}finally{last.fill(0)}}
            finally{chunk.fill(0)}
            stage="readback"
            target.finishWrites();target.openReadback();var total=0L
            while(true){val bytes=target.read()?:break
                try{check(bytes.all{it.toInt()==7});total+=bytes.size}finally{bytes.fill(0)}
            }
            check(total==BYTES&&target.readbackComplete());closeCurrent()
            // Reusing the same already-populated file MUST refuse before writes.
            stage="nonempty"
            val existing=ExperimentalPlaintextDocumentFile(selected().originalOpener(),BYTES){active()};file.set(existing)
            var refused=false
            try{existing.begin()}catch(error:IOException){refused=error.message=="Document destination is not new/empty"}
            check(refused);closeCurrent();verifyUnchanged()
            // A revoked synthetic scope must fail before descriptor allocation.
            // This flag is not a wallet/native presence or authentication bypass.
            stage="revoked"
            val revoked=ExperimentalPlaintextDocumentFile(selected().originalOpener(),1){active()};file.set(revoked)
            permit.set(false);var denied=false
            try{revoked.begin()}catch(error:IOException){denied=error.message=="Document destination scope unavailable"}
            check(denied);closeCurrent();permit.set(true);verifyUnchanged();active()
            // Only this exact newly-created generated URI, after complete byte
            // verification and joined descriptor cleanup. Not product cleanup.
            stage="delete"
            check(DocumentsContract.deleteDocument(activity.contentResolver,uri.get()!!))
            uri.set(null)
            val completed=synchronized(this) {
                // The same monitor owns cancellation enqueue. A cancelled run
                // leaves executor retirement to its joined cleanup branch.
                if(cancelled.get()||!activity.foreground||activity.destroyed)false
                else {finished.set(true);held.compareAndSet(this,null);io.shutdown();cleanup.shutdown();true}
            }
            if(!completed){cancel();return}
            activity.report("PASS: 3 generated local-provider groups; exact 131079 bytes/readback, nonempty refusal, revoked scope; owned fixture removed. Hardware auth NOT TESTED.")
        }
        fun cancel() {
            synchronized(this) {
                if(finished.get()||!cancellation.compareAndSet(false,true))return
                cancelled.set(true)
                cleanup.execute {
                    var failure:Exception?=null
                    fun attempt(action:()->Unit){try{action()}catch(error:Exception){failure=failure?:error}}
                    attempt{capability.get()?.interrupt()};attempt{file.get()?.interrupt()};attempt{reader.get()?.close()}
                    io.execute {
                        attempt{closeCurrent()}
                        val joined=synchronized(this) {
                            val ready=failure==null&&!selectionPending.get()&&uri.get()==null
                            if(ready){finished.set(true);held.compareAndSet(this,null);io.shutdown();cleanup.shutdown()}
                            // Serialize this reset with the result handoff so a
                            // just-arrived callback cannot miss its cleanup join.
                            else cancellation.set(false)
                            ready
                        }
                        // A selected/partial external fixture is never blindly
                        // deleted or retried after a failed/interrupted test.
                        activity.report(if(joined)"CANCELLED: no generated file selected" else "INCONCLUSIVE: ${failureCode?:stage}; pending picker/selected fixture/cleanup retained; no automatic retry or deletion")
                        // A later picker result may advance ownership and rejoin
                        // exact cleanup. It never restarts an interrupted write.
                    }
                }
            }
        }
    }
}
