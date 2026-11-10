package dev.docorg.docorg

import android.app.Activity
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import dev.docorg.docorg.source.ExperimentalGeneratedSource
import dev.docorg.docorg.source.ExperimentalSourceInput
import dev.docorg.docorg.source.ExperimentalSourceLength
import java.io.IOException
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.StandardOpenOption
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Generated-source Android API proof only. No wallet/root/authentication bypass,
 * external URI, user file, picker, camera or permission grant is involved.
 */
class SourceReaderProbeActivity : Activity() {
    private val io=Executors.newSingleThreadExecutor()
    private val resumed=AtomicBoolean(false)
    private val started=AtomicBoolean(false)
    private lateinit var status:TextView
    override fun onCreate(state:Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        status=TextView(this).apply{text="Generated native source API test. No wallet keys or user documents.";textSize=19f}
        val layout=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;setPadding(32,48,32,32);addView(status)}
        layout.addView(Button(this).apply{text="Start source test";setOnClickListener{start()}})
        setContentView(layout)
    }
    override fun onResume(){super.onResume();resumed.set(true);if(intent.getBooleanExtra("runGenerated",false))start()}
    override fun onPause(){resumed.set(false);super.onPause()}
    override fun onDestroy(){resumed.set(false);io.shutdown();super.onDestroy()}
    private fun start(){
        if(!started.compareAndSet(false,true))return
        status.text="Checking generated file/descriptor/EOF ownership..."
        io.execute {
            var source:ExperimentalGeneratedSource?=null
            var failure:Exception?=null
            try {
                val length=196625L
                val generated=ExperimentalGeneratedSource.create(noBackupFilesDir.canonicalFile.toPath(),length){resumed.get()}
                source=generated
                val file=generated.file();val uri=Uri.fromFile(file.toFile())
                val descriptor=contentResolver.openAssetFileDescriptor(uri,"r",CancellationSignal()) ?: error("No input")
                val fd=descriptor.parcelFileDescriptor.fileDescriptor
                val owner=ExperimentalSourceInput()
                try {
                    val declared=descriptor.declaredLength
                    val expected=if(declared>=0)declared else descriptor.parcelFileDescriptor.statSize
                    check(expected==length)
                    val bounds=ExperimentalSourceLength(250L*1024*1024,expected)
                    owner.install(descriptor.createInputStream())
                    val bytes=ByteArray(65536);var seen=0L
                    while(true) {
                        check(resumed.get())
                        val count=owner.get().read(bytes)
                        if(count<0){descriptor.parcelFileDescriptor.checkError();bounds.finish();break}
                        bounds.accept(count)
                        for(i in 0 until count){check((bytes[i].toInt() and 255)==((seen+i)%251).toInt())}
                        seen+=count
                    }
                    bytes.fill(0);check(seen==length)
                } finally {owner.close()}
                check(!fd.valid())
                val late=contentResolver.openAssetFileDescriptor(uri,"r",CancellationSignal()) ?: error("No late input")
                val lateFd=late.parcelFileDescriptor.fileDescriptor
                val cancelled=ExperimentalSourceInput();cancelled.close()
                try {cancelled.install(late.createInputStream());error("Late source accepted")}
                catch(expected:IOException) {check(!lateFd.valid())}
                finally {cancelled.close()}
                val changed=contentResolver.openAssetFileDescriptor(uri,"r",CancellationSignal()) ?: error("No changed input")
                val original=changed.parcelFileDescriptor.statSize;check(original==length)
                FileChannel.open(file,StandardOpenOption.WRITE).use{it.truncate(65537);it.force(true)}
                val truncated=ExperimentalSourceLength(250L*1024*1024,original)
                changed.createInputStream().use { input ->
                    val bytes=ByteArray(65536)
                    while(true){val count=input.read(bytes);if(count<0)break;truncated.accept(count)}
                }
                try{truncated.finish();error("Truncated source accepted")}catch(expected:IOException){}
                generated.close();source=null
                check(!Files.exists(file.parent));check(resumed.get())
            } catch(error:Exception){failure=error}
            finally {try{source?.close()}catch(cleanup:Exception){if(failure==null)failure=cleanup}}
            val error=failure
            android.util.Log.i("DocSafeSourceProbe",if(error==null)"PASS_NATIVE_SOURCE_READER plain_bytes=196625 truncated_bytes=65537 source_closed=true" else "FAIL_NATIVE_SOURCE_READER_${error.javaClass.simpleName}")
            runOnUiThread {status.text=if(error==null)"PASS: generated ContentResolver bytes, descriptor closure, late input refusal, actual truncation and owned fixture cleanup." else "INCONCLUSIVE: ${error.javaClass.simpleName}; preserve generated evidence."}
        }
    }
}
