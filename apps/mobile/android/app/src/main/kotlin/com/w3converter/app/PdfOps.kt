package com.w3converter.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Matrix as AndroidMatrix
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.os.ParcelFileDescriptor
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.cos.COSBase
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.multipdf.PDFMergerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDFormXObject
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.util.Matrix
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.IdentityHashMap
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A job was cancelled from the app. */
class CancelledException : Exception("cancelled")

/** A PDF needs a password (or the one given was wrong). */
class PasswordException : Exception("password")

/** Reports progress and answers "has this job been cancelled?". */
interface JobControl {
    fun progress(done: Int, total: Int)
    fun checkCancelled()
}

/**
 * Every PDF operation W3Converter offers, done on the phone with PdfBox-Android
 * (editing) and Android's PdfRenderer (page pictures). Nothing here touches the network.
 *
 * Each operation reads its inputs from files, writes one new output file and never
 * changes an input. Call [init] once before anything else.
 */
object PdfOps {
    private lateinit var tempDir: File

    fun init(context: Context) {
        PDFBoxResourceLoader.init(context.applicationContext)
        tempDir = File(context.cacheDir, "pdfbox").apply { mkdirs() }
    }

    internal fun memory(): MemoryUsageSetting =
        MemoryUsageSetting.setupMixed(24L * 1024 * 1024).setTempDir(tempDir)

    internal fun open(path: String, password: String? = null): PDDocument {
        val file = File(path)
        try {
            return if (password == null) {
                PDDocument.load(file, memory())
            } else {
                PDDocument.load(file, password, memory())
            }
        } catch (e: InvalidPasswordException) {
            throw PasswordException()
        }
    }

    internal fun save(doc: PDDocument, output: String): Map<String, Any> {
        val out = File(output)
        out.parentFile?.mkdirs()
        doc.save(out)
        val pages = doc.numberOfPages
        return mapOf("path" to out.absolutePath, "pages" to pages, "bytes" to out.length())
    }

    // ---------------------------------------------------------------- reading

    /** Page count, and whether the file needs a password to open. */
    fun info(path: String): Map<String, Any> {
        return try {
            open(path).use { doc ->
                mapOf("pages" to doc.numberOfPages, "encrypted" to false, "bytes" to File(path).length())
            }
        } catch (e: PasswordException) {
            mapOf("pages" to -1, "encrypted" to true, "bytes" to File(path).length())
        }
    }

    private var rendererPath: String? = null
    private var rendererFd: ParcelFileDescriptor? = null
    private var renderer: PdfRenderer? = null

    /** A JPEG picture of one page, [width] pixels wide. Call from one thread only. */
    fun renderPage(path: String, pageIndex: Int, width: Int): ByteArray {
        if (rendererPath != path) {
            closeRenderer()
            val fd = ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY)
            try {
                renderer = PdfRenderer(fd)
            } catch (e: SecurityException) {
                fd.close()
                throw PasswordException()
            }
            rendererFd = fd
            rendererPath = path
        }
        val r = renderer!!
        val page = r.openPage(pageIndex.coerceIn(0, r.pageCount - 1))
        try {
            val w = width.coerceIn(48, 2400)
            val h = max(1, (w.toFloat() * page.height / page.width).roundToInt())
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val bytes = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 86, bytes)
            bitmap.recycle()
            return bytes.toByteArray()
        } finally {
            page.close()
        }
    }

    fun closeRenderer() {
        try {
            renderer?.close()
        } catch (_: Exception) {
        }
        try {
            rendererFd?.close()
        } catch (_: Exception) {
        }
        renderer = null
        rendererFd = null
        rendererPath = null
    }

    // ---------------------------------------------------------------- page tools

    /** Joins whole files in the given order. */
    fun merge(inputs: List<String>, output: String, job: JobControl): Map<String, Any> {
        job.checkCancelled()
        val merger = PDFMergerUtility()
        for (path in inputs) {
            // A locked file cannot be merged: say so before any work is done.
            if (info(path)["encrypted"] == true) throw PasswordException()
            merger.addSource(File(path))
        }
        merger.destinationFileName = output
        job.progress(0, 1)
        merger.mergeDocuments(memory())
        job.progress(1, 1)
        return File(output).let { out ->
            mapOf("path" to out.absolutePath, "pages" to (info(output)["pages"] as Int), "bytes" to out.length())
        }
    }

    /**
     * Builds a new file from pages of one file: any order, any subset, repeats allowed,
     * each page turned by a multiple of 90 degrees. Covers split, extract, delete,
     * reorder and rotate.
     */
    fun pages(input: String, output: String, specs: List<Map<String, Any>>, job: JobControl): Map<String, Any> {
        open(input).use { src ->
            PDDocument(memory()).use { dest ->
                specs.forEachIndexed { i, spec ->
                    job.checkCancelled()
                    val index = (spec["index"] as Number).toInt()
                    val turn = (spec["rotate"] as? Number)?.toInt() ?: 0
                    val page = dest.importPage(src.getPage(index))
                    page.rotation = ((page.rotation + turn) % 360 + 360) % 360
                    job.progress(i + 1, specs.size)
                }
                return save(dest, output)
            }
        }
    }

    // ---------------------------------------------------------------- pictures

    private fun pageBox(size: String): PDRectangle? = when (size) {
        "letter" -> PDRectangle.LETTER
        "a4" -> PDRectangle.A4
        else -> null // "fit": the page takes the picture's own proportions
    }

    /** Reads a photo at a sensible size, upright as the camera saw it. */
    private fun loadPicture(path: String, maxSide: Int): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IllegalArgumentException("not a picture")
        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= maxSide) sample *= 2
        val decoded = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: throw IllegalArgumentException("not a picture")
        val turn = try {
            when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        } catch (_: Exception) {
            0f
        }
        var bitmap = decoded
        if (turn != 0f) {
            val m = AndroidMatrix().apply { postRotate(turn) }
            bitmap = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, m, true)
            if (bitmap !== decoded) decoded.recycle()
        }
        val longest = max(bitmap.width, bitmap.height)
        if (longest > maxSide) {
            val scale = maxSide.toFloat() / longest
            val scaled = Bitmap.createScaledBitmap(
                bitmap, max(1, (bitmap.width * scale).roundToInt()), max(1, (bitmap.height * scale).roundToInt()), true
            )
            if (scaled !== bitmap) bitmap.recycle()
            bitmap = scaled
        }
        return bitmap
    }

    /** One page per picture, each picture centred and scaled to fit inside the margin. */
    fun imagesToPdf(
        inputs: List<String>, output: String, size: String, marginPt: Float, quality: Int, job: JobControl
    ): Map<String, Any> {
        PDDocument(memory()).use { doc ->
            inputs.forEachIndexed { i, path ->
                job.checkCancelled()
                val bitmap = loadPicture(path, 3000)
                try {
                    val image = JPEGFactory.createFromImage(doc, bitmap, quality.coerceIn(30, 95) / 100f)
                    val fixed = pageBox(size)
                    val box = if (fixed != null) {
                        // Landscape pictures get a landscape page.
                        if (bitmap.width > bitmap.height) PDRectangle(fixed.height, fixed.width) else fixed
                    } else {
                        // 150 dpi: a phone photo becomes a page of a familiar size.
                        PDRectangle(bitmap.width * 72f / 150f + 2 * marginPt, bitmap.height * 72f / 150f + 2 * marginPt)
                    }
                    val page = PDPage(box)
                    doc.addPage(page)
                    val room = PDRectangle(box.width - 2 * marginPt, box.height - 2 * marginPt)
                    val scale = min(room.width / bitmap.width, room.height / bitmap.height)
                    val w = bitmap.width * scale
                    val h = bitmap.height * scale
                    PDPageContentStream(doc, page).use { cs ->
                        cs.drawImage(image, (box.width - w) / 2f, (box.height - h) / 2f, w, h)
                    }
                } finally {
                    bitmap.recycle()
                }
                job.progress(i + 1, inputs.size)
            }
            return save(doc, output)
        }
    }

    // ---------------------------------------------------------------- compress

    /**
     * Shrinks a file by re-saving the pictures inside it as JPEG at [quality], no larger
     * than [maxSide] pixels. Text, vector drawings and fonts stay exactly as they were.
     * Pictures with transparency and tiny pictures are left alone, and a picture is only
     * replaced when the new one is smaller.
     */
    fun compress(input: String, output: String, quality: Int, maxSide: Int, job: JobControl): Map<String, Any> {
        open(input).use { doc ->
            val done = IdentityHashMap<COSBase, PDImageXObject?>()
            val total = doc.numberOfPages
            for (i in 0 until total) {
                job.checkCancelled()
                doc.getPage(i).resources?.let { shrinkImages(doc, it, quality, maxSide, done, 0) }
                job.progress(i + 1, total)
            }
            val result = save(doc, output)
            val before = File(input).length()
            return result + mapOf("before" to before)
        }
    }

    private fun shrinkImages(
        doc: PDDocument, res: PDResources, quality: Int, maxSide: Int,
        done: IdentityHashMap<COSBase, PDImageXObject?>, depth: Int
    ) {
        if (depth > 6) return
        for (name in res.xObjectNames.toList()) {
            val xobject = try {
                res.getXObject(name)
            } catch (_: Exception) {
                null
            } ?: continue
            when (xobject) {
                is PDImageXObject -> {
                    val key = xobject.cosObject
                    if (done.containsKey(key)) {
                        done[key]?.let { res.put(name, it) }
                        continue
                    }
                    val smaller = try {
                        shrinkOne(doc, xobject, quality, maxSide)
                    } catch (_: Exception) {
                        null // an unusual colour space or filter: keep the original
                    }
                    done[key] = smaller
                    smaller?.let { res.put(name, it) }
                }
                is PDFormXObject -> xobject.resources?.let { shrinkImages(doc, it, quality, maxSide, done, depth + 1) }
            }
        }
    }

    private fun shrinkOne(doc: PDDocument, image: PDImageXObject, quality: Int, maxSide: Int): PDImageXObject? {
        if (image.width * image.height < 120 * 120) return null
        // A huge picture (or a file that claims one) would need gigabytes to decode: keep it.
        if (image.width.toLong() * image.height > 40_000_000L) return null
        if (image.cosObject.containsKey(COSName.SMASK) || image.isStencil) return null
        val original = image.cosObject.length
        var bitmap: Bitmap = image.image ?: return null
        val longest = max(bitmap.width, bitmap.height)
        if (longest > maxSide) {
            val scale = maxSide.toFloat() / longest
            val scaled = Bitmap.createScaledBitmap(
                bitmap, max(1, (bitmap.width * scale).roundToInt()), max(1, (bitmap.height * scale).roundToInt()), true
            )
            if (scaled !== bitmap) bitmap.recycle()
            bitmap = scaled
        }
        val replacement = JPEGFactory.createFromImage(doc, bitmap, quality.coerceIn(20, 95) / 100f)
        bitmap.recycle()
        return if (replacement.cosObject.length < original * 0.95) replacement else null
    }

    // ---------------------------------------------------------------- security

    /** Locks a file with a password (AES-256). The same password opens it and edits it. */
    fun protect(input: String, output: String, password: String): Map<String, Any> {
        if (password.isEmpty()) throw IllegalArgumentException("empty password")
        open(input).use { doc ->
            val policy = StandardProtectionPolicy(password, password, AccessPermission())
            policy.encryptionKeyLength = 256
            doc.protect(policy)
            return save(doc, output)
        }
    }

    /** Removes the password from a file, given the password. */
    fun unlock(input: String, output: String, password: String): Map<String, Any> {
        open(input, password).use { doc ->
            doc.isAllSecurityToBeRemoved = true
            return save(doc, output)
        }
    }

    // ---------------------------------------------------------------- sign

    /**
     * Draws a picture (a signature) on one page. The place is given as fractions of the
     * page as it is shown on screen (top-left origin), so turned pages come out right.
     */
    fun stamp(
        input: String, output: String, pageIndex: Int, imagePath: String,
        fx: Float, fy: Float, fw: Float, fh: Float, password: String?
    ): Map<String, Any> {
        open(input, password).use { doc ->
            if (password != null) doc.isAllSecurityToBeRemoved = true
            val page = doc.getPage(pageIndex)
            val box = page.cropBox
            val w = box.width
            val h = box.height
            val turn = ((page.rotation % 360) + 360) % 360
            val shownW = if (turn == 90 || turn == 270) h else w
            val shownH = if (turn == 90 || turn == 270) w else h
            // Maps the upright, as-shown page (origin bottom-left) onto the page's own space.
            val m = when (turn) {
                90 -> Matrix(0f, 1f, -1f, 0f, w, 0f)
                180 -> Matrix(-1f, 0f, 0f, -1f, w, h)
                270 -> Matrix(0f, -1f, 1f, 0f, 0f, h)
                else -> Matrix(1f, 0f, 0f, 1f, 0f, 0f)
            }
            val bitmap = BitmapFactory.decodeFile(imagePath) ?: throw IllegalArgumentException("no signature")
            val image = LosslessFactory.createFromImage(doc, bitmap)
            bitmap.recycle()
            PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true).use { cs ->
                cs.saveGraphicsState()
                cs.transform(Matrix(1f, 0f, 0f, 1f, box.lowerLeftX, box.lowerLeftY))
                cs.transform(m)
                cs.drawImage(image, fx * shownW, shownH - (fy + fh) * shownH, fw * shownW, fh * shownH)
                cs.restoreGraphicsState()
            }
            return save(doc, output)
        }
    }
}
