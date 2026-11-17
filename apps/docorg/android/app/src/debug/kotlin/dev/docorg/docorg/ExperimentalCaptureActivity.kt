package dev.docorg.docorg

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.content.res.ColorStateList
import android.graphics.ImageFormat
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.util.Size
import android.view.Gravity
import android.view.WindowManager
import android.widget.*
import androidx.camera.core.*
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import dev.docorg.docorg.source.ExperimentalCaptureJpeg
import dev.docorg.docorg.source.ExperimentalCaptureTransfer
import dev.docorg.docorg.view.ExperimentalPrivateViewBuffer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/** Non-exported capture candidate. CameraX in-memory callback ONLY, never
 * OutputFileOptions, MediaStore/gallery, external camera app or a plaintext file.
 * Native source admission remains false; this is not a real-intake release.
 */
class ExperimentalCaptureActivity : Activity(),LifecycleOwner {
    companion object {
        private var owner:ExperimentalCaptureActivity?=null // main thread only
        private val transfers=ExperimentalCaptureTransfer<ParcelFileDescriptor>()
        fun reserve():String {
            check(android.os.Looper.myLooper()==android.os.Looper.getMainLooper())
            check(owner==null)
            val ticket=java.util.UUID.randomUUID().toString().replace("-","")
            transfers.reserve(ticket);return ticket
        }
        fun cancelPending(ticket:String,complete:(Exception?)->Unit) {
            check(android.os.Looper.myLooper()==android.os.Looper.getMainLooper())
            if(!transfers.matches(ticket)){complete(null);return}
            val active=owner
            // A late Activity must claim this exact still-live reservation
            // before allocating a camera or capture buffer.
            fun afterJoin(error:Exception?) {
                if(error!=null){complete(error);return}
                try{transfers.cancel(ticket)}catch(cleanup:Exception){complete(cleanup);return}
                complete(null)
            }
            if(active==null)afterJoin(null)else active.cancelAndAwait(::afterJoin)
        }
        fun claimPending(ticket:String,bytes:Long,current:()->Boolean,complete:(ParcelFileDescriptor?,Exception?)->Unit) {
            check(android.os.Looper.myLooper()==android.os.Looper.getMainLooper())
            if(!transfers.matches(ticket)){complete(null,java.io.IOException("Capture ticket unavailable"));return}
            fun afterJoin(error:Exception?) {
                if(error!=null){complete(null,error);return}
                if(!current()) {
                    try{transfers.cancel(ticket)}catch(cleanup:Exception){complete(null,cleanup);return}
                    complete(null,java.io.IOException("Capture caller revoked"));return
                }
                val input=try{transfers.claim(ticket,bytes)}catch(failure:Exception){complete(null,failure);return}
                complete(input,null)
            }
            val active=owner
            if(active==null)afterJoin(null)else active.cancelAndAwait(::afterJoin)
        }
    }
    private val registry=LifecycleRegistry(this)
    override val lifecycle:Lifecycle get()=registry
    private val worker=Executors.newSingleThreadExecutor()
    private val active=AtomicBoolean(false)
    private val busy=AtomicBoolean(false)
    private val failedStage=java.util.concurrent.atomic.AtomicReference<ExperimentalPrivateViewBuffer?>()
    private val failedTransfer=java.util.concurrent.atomic.AtomicReference<ParcelFileDescriptor?>()
    private val main=android.os.Handler(android.os.Looper.getMainLooper())
    private var closing=false
    private var cleanupQueued=false
    private var closed=false
    private val waiters=mutableListOf<(Exception?)->Unit>()
    private val timeout=Runnable {
        val callbacks=waiters.toList();waiters.clear()
        callbacks.forEach{it(java.io.IOException("Capture cleanup pending"))}
    }
    private var destroyed=false
    private var binding=false
    private var awaitingPermission=false
    private var permissionRequested=false
    private var provider:ProcessCameraProvider?=null
    private var capture:ImageCapture?=null
    private var preview:Preview?=null
    private lateinit var surface:PreviewView
    private lateinit var status:TextView
    private lateinit var shutter:ImageButton
    override fun onCreate(state:Bundle?) {
        super.onCreate(state);registry.handleLifecycleEvent(Lifecycle.Event.ON_CREATE)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE or WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        setResult(RESULT_CANCELED)
        if(owner!=null || !transfers.accepts(intent.getStringExtra("docsafe.capture.ticket"))) {
            closed=true;finish();return
        }
        owner=this
        val root=LinearLayout(this).apply{layoutDirection=docSafeInterfaceLayoutDirection(this@ExperimentalCaptureActivity);orientation=LinearLayout.VERTICAL;setBackgroundColor(getColor(R.color.docsafe_ink))}
        surface=PreviewView(this).apply{implementationMode=PreviewView.ImplementationMode.COMPATIBLE}
        root.addView(surface,LinearLayout.LayoutParams(-1,0,1f))
        status=TextView(this).apply{setTextColor(Color.WHITE);gravity=Gravity.CENTER;setPadding(24,16,24,16);text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_preparing)}
        root.addView(status)
        val actions=LinearLayout(this).apply{gravity=Gravity.CENTER;setPadding(24,16,24,24)}
        fun dp(value:Int)=(value*resources.displayMetrics.density+0.5f).toInt()
        fun action(icon:Int,label:String,press:()->Unit):ImageButton {
            val column=LinearLayout(this).apply{orientation=LinearLayout.VERTICAL;gravity=Gravity.CENTER}
            val button=ImageButton(this).apply{setImageResource(icon);contentDescription=label;setBackgroundColor(Color.TRANSPARENT);imageTintList=ColorStateList(arrayOf(intArrayOf(-android.R.attr.state_enabled),intArrayOf()),intArrayOf(getColor(R.color.docsafe_disabled_foreground),getColor(R.color.docsafe_accent)));setOnClickListener{press()}}
            column.addView(button,LinearLayout.LayoutParams(dp(64),dp(56)))
            column.addView(TextView(this).apply{importantForAccessibility=android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO;text=label;textSize=10f;setTextColor(Color.WHITE);gravity=Gravity.CENTER})
            actions.addView(column,LinearLayout.LayoutParams(0,-2,1f));return button
        }
        action(android.R.drawable.ic_menu_close_clear_cancel,docSafeInterfaceText(this,R.string.docsafe_camera_cancel)){finish()}
        action(android.R.drawable.ic_menu_rotate,docSafeInterfaceText(this,R.string.docsafe_camera_switch)){if(!busy.get() && !binding){frontCamera=!frontCamera;unbind();startCamera()}}
        shutter=action(android.R.drawable.ic_menu_camera,docSafeInterfaceText(this,R.string.docsafe_camera_capture)){take()}
        shutter.isEnabled=false
        root.addView(actions);setContentView(root)
    }
    override fun onStart(){super.onStart();registry.handleLifecycleEvent(Lifecycle.Event.ON_START)}
    override fun onResume(){super.onResume();active.set(!closing && !closed);registry.handleLifecycleEvent(Lifecycle.Event.ON_RESUME);startCamera()}
    override fun onPause(){active.set(false);registry.handleLifecycleEvent(Lifecycle.Event.ON_PAUSE);unbind();if(!awaitingPermission || busy.get())cancelAndAwait{};super.onPause()}
    override fun onStop(){registry.handleLifecycleEvent(Lifecycle.Event.ON_STOP);if(awaitingPermission)cancelAndAwait{};super.onStop()}
    override fun onDestroy(){destroyed=true;active.set(false);unbind();registry.handleLifecycleEvent(Lifecycle.Event.ON_DESTROY);cancelAndAwait{};if(closed)worker.shutdown();super.onDestroy()}
    private fun cancelAndAwait(complete:(Exception?)->Unit) {
        active.set(false);unbind()
        if(closed){complete(null);return}
        waiters.add(complete);closing=true
        main.removeCallbacks(timeout);main.postDelayed(timeout,5000)
        queueCleanup()
    }
    private fun queueCleanup() {
        // A queue barrier ALONE is insufficient: CameraX may allocate/deliver
        // ImageProxy AFTER unbind. Wait for the outstanding callback itself.
        if(!closing || cleanupQueued || busy.get())return
        cleanupQueued=true
        worker.execute {
            var failure:Exception?=null
            try{failedStage.get()?.close();failedStage.set(null);failedTransfer.get()?.close();failedTransfer.set(null)}
            catch(error:Exception){failure=error}
            main.post {
                cleanupQueued=false;main.removeCallbacks(timeout)
                if(failure==null){closed=true;if(owner===this)owner=null}
                else closing=false // preserve exact failed owners and allow retry
                val callbacks=waiters.toList();waiters.clear();callbacks.forEach{it(failure)}
                if(!isFinishing && !destroyed)finish()
                if(destroyed && closed)worker.shutdown()
            }
        }
    }
    private fun captureFinished(){busy.set(false);main.post{queueCleanup()}}
    private fun unbind(){val bound=mutableListOf<UseCase>();preview?.let{bound.add(it)};capture?.let{bound.add(it)};if(bound.isNotEmpty())provider?.unbind(*bound.toTypedArray());preview=null;capture=null}
    override fun onRequestPermissionsResult(request:Int,permissions:Array<out String>,results:IntArray) {
        super.onRequestPermissionsResult(request,permissions,results)
        if(request==91){awaitingPermission=false;if(active.get())startCamera()}
    }
    private fun startCamera() {
        if(destroyed || !active.get() || binding || capture!=null)return
        if(checkSelfPermission(Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED) {
            shutter.isEnabled=false
            status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_permission)
            // The user already chose Capture. Ask immediately on entering this
            // screen, once per entry; denial/resume must not create a prompt loop.
            if(!permissionRequested && !awaitingPermission) {
                permissionRequested=true
                awaitingPermission=true
                try { requestPermissions(arrayOf(Manifest.permission.CAMERA),91) }
                catch(_:SecurityException) { awaitingPermission=false }
            }
            return
        }
        binding=true
        shutter.isEnabled=false
        status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_preparing)
        val future=ProcessCameraProvider.getInstance(this)
        future.addListener({
            binding=false
            if(destroyed || !active.get())return@addListener
            try {
                val camera=future.get();provider=camera
                val selector=ResolutionSelector.Builder()
                    .setResolutionStrategy(ResolutionStrategy(Size(3264,2448),ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER))
                    .setResolutionFilter{sizes,_->sizes.filter{it.width in 480..4096 && it.height in 480..4096 && it.width.toLong()*it.height<=12_582_912}}
                    .build()
                val image=ImageCapture.Builder().setOutputFormat(ImageCapture.OUTPUT_FORMAT_JPEG)
                    .setCaptureMode(ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY).setResolutionSelector(selector)
                    .setTargetRotation(surface.display.rotation).build()
                val view=Preview.Builder().build();view.setSurfaceProvider(surface.surfaceProvider)
                val lens = if(frontCamera) CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
                check(camera.hasCamera(lens))
                camera.bindToLifecycle(this,lens,view,image)
                preview=view;capture=image;status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_instruction);shutter.isEnabled=true
            } catch(_:Exception){unbind();status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_unavailable);shutter.isEnabled=true}
        },mainExecutor)
    }
    private var frontCamera = false
    private fun take() {
        if(destroyed || !active.get())return
        if(failedStage.get()!=null || failedTransfer.get()!=null){status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_cleanup);return}
        if(checkSelfPermission(Manifest.permission.CAMERA)!=PackageManager.PERMISSION_GRANTED){startCamera();return}
        val image=capture ?: run{startCamera();return}
        if(!busy.compareAndSet(false,true))return
        shutter.isEnabled=false;image.targetRotation=surface.display.rotation
        val callback=object:ImageCapture.OnImageCapturedCallback(){
            override fun onCaptureSuccess(proxy:ImageProxy) {
                var stage:ExperimentalPrivateViewBuffer?=null
                var transfer:ParcelFileDescriptor?=null
                var imageClosed=false
                try {
                    check(active.get() && !destroyed && proxy.format==ImageFormat.JPEG && proxy.planes.size==1)
                    check(proxy.width in 480..4096 && proxy.height in 480..4096 && proxy.width.toLong()*proxy.height<=12_582_912)
                    val buffer=ExperimentalPrivateViewBuffer(-1);stage=buffer
                    ExperimentalCaptureJpeg.stage(proxy.planes[0].buffer,proxy.imageInfo.rotationDegrees){chunk->
                        check(active.get() && !destroyed);buffer.append(chunk)
                    }
                    buffer.seal()
                    val loan=buffer.duplicateForRender()
                    try{transfer=ParcelFileDescriptor.dup(loan.fileDescriptor)}finally{buffer.releaseReader(loan)}
                    val ready=transfer!!;val bytes=buffer.size()
                    buffer.close();stage=null
                    proxy.close();imageClosed=true
                    runOnUiThread {
                        var published=false
                        try {
                            if(active.get() && !destroyed) {
                                val ticket=intent.getStringExtra("docsafe.capture.ticket") ?: error("Capture ticket missing")
                                transfers.publish(ticket,ready,bytes);published=true
                                // Android forbids FD-bearing Activity results. The
                                // main-thread broker retains the sealed FD until
                                // the exact caller joins and claims its ticket.
                                setResult(RESULT_OK,Intent().putExtra("docsafe.capture.ticket",ticket).putExtra("docsafe.capture.bytes",bytes))
                                finish()
                            }
                        } finally {if(!published)try{ready.close()}catch(_:Exception){failedTransfer.set(ready)}}
                    }
                    transfer=null
                } catch(_:Exception) {
                    runOnUiThread{if(active.get() && !destroyed){status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_prepare_failed);shutter.isEnabled=true}}
                } finally {
                    try{if(!imageClosed)proxy.close()}finally{
                        try{transfer?.close()}catch(_:Exception){failedTransfer.set(transfer)}finally{
                            try{stage?.close()}catch(_:Exception){failedStage.set(stage)}
                            captureFinished()
                        }
                    }
                }
            }
            override fun onError(error:ImageCaptureException) {
                captureFinished();runOnUiThread{if(active.get() && !destroyed){status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_failed);shutter.isEnabled=true}}
            }
        }
        try{image.takePicture(worker,callback)}catch(_:Exception){captureFinished();status.text=docSafeInterfaceText(this@ExperimentalCaptureActivity,R.string.docsafe_camera_failed);shutter.isEnabled=true}
    }
}
