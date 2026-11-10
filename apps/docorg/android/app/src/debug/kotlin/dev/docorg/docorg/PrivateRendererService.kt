package dev.docorg.docorg

import android.app.Service
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.os.*
import android.system.Os
import dev.docorg.docorg.view.ExperimentalPrivateViewBuffer
import java.io.IOException
import java.util.concurrent.Executors
import kotlin.math.min
import kotlin.math.sqrt

/** One render job per isolated, permissionless process. Receives an immutable
 * anonymous original FD, never wallet keys, paths, URLs or account state.
 * Parent must join Binder death on CANCEL before releasing its session owner.
 * Debug feasibility only; no real-intake admission or Flutter bridge yet.
 */
class PrivateRendererService : Service() {
    private val worker = Executors.newSingleThreadExecutor()
    private var used = false
    private var original: ParcelFileDescriptor? = null
    private var frame: ExperimentalPrivateViewBuffer? = null
    private val messenger = Messenger(Handler(Looper.getMainLooper()) { message ->
        when (message.what) {
            2 -> terminate()
            1 -> {
                @Suppress("DEPRECATION")
                val input = message.data.getParcelable<ParcelFileDescriptor>("input")
                if (used || input == null) {
                    input?.close(); message.replyTo?.send(Message.obtain(null, 4)); true
                } else {
                    used = true; original = input
                    val reply = message.replyTo
                    val expected = message.data.getLong("bytes", -1)
                    val kind = message.data.getString("kind")
                    val page = message.data.getInt("page", -1)
                    worker.execute { render(input, expected, kind, page, reply) }
                    true
                }
            }
            else -> true
        }
    })
    override fun onBind(intent: Intent): IBinder = messenger.binder
    override fun onUnbind(intent: Intent): Boolean { terminate(); return false }
    override fun onDestroy() { terminate(); super.onDestroy() }
    private fun terminate(): Boolean {
        // This process hosts ONLY this isolated service. Termination releases
        // decoder/native handles even if a malformed input stalls its worker.
        android.os.Process.killProcess(android.os.Process.myPid())
        return true
    }

    private fun dimensions(width: Int, height: Int): Pair<Int, Int> {
        require(width in 1..40000 && height in 1..40000)
        require(width.toLong() * height <= 40_000_000)
        val scale = min(1.0, min(1440.0 / maxOf(width,height), sqrt(2_000_000.0 / (width.toDouble()*height))))
        return maxOf(1,(width*scale).toInt()) to maxOf(1,(height*scale).toInt())
    }
    private fun render(input: ParcelFileDescriptor, expected: Long, kind: String?, page: Int, reply: Messenger?) {
        var bitmap: Bitmap? = null
        var phase = 1
        try {
            require(checkSelfPermission(android.Manifest.permission.INTERNET) == android.content.pm.PackageManager.PERMISSION_DENIED)
            require(checkSelfPermission(android.Manifest.permission.CAMERA) == android.content.pm.PackageManager.PERMISSION_DENIED)
            phase = 2
            require(reply != null && expected in 1..ExperimentalPrivateViewBuffer.MAX_BYTES)
            require(Os.fstat(input.fileDescriptor).st_size == expected)
            require((Os.fcntlInt(input.fileDescriptor, 1034, 0) and 15) == 15)
            Os.lseek(input.fileDescriptor,0,android.system.OsConstants.SEEK_SET)
            val signature = ByteArray(8)
            val count = Os.pread(input.fileDescriptor, signature, 0, signature.size, 0)
            val media=if(kind=="auto")when {
                count==8 && signature.contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10))->"image/png"
                count>=5 && signature.copyOfRange(0,5).contentEquals(byteArrayOf(37,80,68,70,45))->"application/pdf"
                count>=3 && signature[0]==0xff.toByte() && signature[1]==0xd8.toByte() && signature[2]==0xff.toByte()->"image/jpeg"
                else->throw IOException("Unsupported private media")
            }else kind
            var pages = 1
            phase = 3
            when (media) {
                "application/pdf" -> {
                    require(count >= 5 && signature.copyOfRange(0,5).contentEquals(byteArrayOf(37,80,68,70,45)))
                    val pdfInput = ParcelFileDescriptor.dup(input.fileDescriptor)
                    phase = 4
                    try { PdfRenderer(pdfInput).use { pdf ->
                        pages = pdf.pageCount; require(pages in 1..100 && page in 0 until pages)
                        pdf.openPage(page).use { selected ->
                            val (width,height) = dimensions(selected.width,selected.height)
                            bitmap = Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888)
                            bitmap!!.eraseColor(Color.WHITE)
                            selected.render(bitmap!!,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        }
                    } } finally { pdfInput.close() }
                }
                "image/png", "image/jpeg" -> {
                    require(page == 0)
                    if (media == "image/png") require(count == 8 && signature.contentEquals(byteArrayOf(-119,80,78,71,13,10,26,10)))
                    else require(count >= 3 && signature[0] == 0xff.toByte() && signature[1] == 0xd8.toByte() && signature[2] == 0xff.toByte())
                    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    phase = 4
                    Os.lseek(input.fileDescriptor,0,android.system.OsConstants.SEEK_SET)
                    BitmapFactory.decodeFileDescriptor(input.fileDescriptor,null,bounds)
                    val (width,height) = dimensions(bounds.outWidth,bounds.outHeight)
                    val options = BitmapFactory.Options().apply {
                        inPreferredConfig = Bitmap.Config.ARGB_8888
                        inSampleSize = 1
                        while ((bounds.outWidth.toLong()/inSampleSize)*(bounds.outHeight/inSampleSize) > 2_000_000L ||
                            bounds.outWidth/inSampleSize > 1440 || bounds.outHeight/inSampleSize > 1440) inSampleSize *= 2
                    }
                    Os.lseek(input.fileDescriptor,0,android.system.OsConstants.SEEK_SET)
                    bitmap = BitmapFactory.decodeFileDescriptor(input.fileDescriptor,null,options) ?: throw IOException("Unsupported image")
                    require(bitmap!!.width <= maxOf(width,1440) && bitmap!!.height <= maxOf(height,1440))
                    require(bitmap!!.width.toLong()*bitmap!!.height <= 2_000_000)
                    if(media=="image/jpeg") {
                        Os.lseek(input.fileDescriptor,0,android.system.OsConstants.SEEK_SET)
                        val orientation=android.media.ExifInterface(input.fileDescriptor)
                            .getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION,1)
                        require(orientation in 0..8)
                        if(orientation>1) {
                            val matrix=Matrix()
                            when(orientation) {
                                2->matrix.setScale(-1f,1f)
                                3->matrix.setRotate(180f)
                                4->matrix.setScale(1f,-1f)
                                5->{matrix.setRotate(90f);matrix.postScale(-1f,1f)}
                                6->matrix.setRotate(90f)
                                7->{matrix.setRotate(90f);matrix.postScale(1f,-1f)}
                                8->matrix.setRotate(270f)
                            }
                            val original=bitmap!!
                            bitmap=Bitmap.createBitmap(original,0,0,original.width,original.height,matrix,true)
                            if(bitmap!==original)original.recycle()
                        }
                    }
                }
                else -> throw IOException("Unsupported private view type")
            }
            signature.fill(0)
            phase = 5
            val rendered = bitmap ?: throw IOException("No frame")
            val width = rendered.width; val height = rendered.height
            val output = ExperimentalPrivateViewBuffer(width.toLong()*height*4); frame = output
            val colors = IntArray(width); val row = ByteArray(width*4)
            try {
                for (y in 0 until height) {
                    rendered.getPixels(colors,0,width,0,y,width,1)
                    for (x in 0 until width) {
                        val value = colors[x]; val offset = x*4
                        row[offset] = (value ushr 16).toByte(); row[offset+1] = (value ushr 8).toByte()
                        row[offset+2] = value.toByte(); row[offset+3] = (value ushr 24).toByte()
                    }
                    output.append(row)
                }
            } finally { colors.fill(0); row.fill(0) }
            output.seal()
            val pixels = output.duplicateForRender()
            phase = 6
            try {
                reply.send(Message.obtain(null,3).apply { data = Bundle().apply {
                    putParcelable("pixels",pixels); putInt("width",width); putInt("height",height)
                    putInt("pages",pages); putInt("page",page); putInt("pid",android.os.Process.myPid())
                    putInt("uid",android.os.Process.myUid())
                } })
            } finally { output.releaseReader(pixels) }
        } catch (_: Exception) {
            try { reply?.send(Message.obtain(null,4).apply { arg1 = phase }) } catch (_: Exception) { }
        } finally {
            bitmap?.recycle()
            try { original?.close(); original = null } catch (_: Exception) { }
        }
        // Keep the isolated frame owner alive only until the parent cancels or
        // unbinds; the parent joins process death, including failure/timeout.
    }
}
