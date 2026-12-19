package com.w3converter.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.devanagari.DevanagariTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.tom_roush.pdfbox.cos.COSArray
import com.tom_roush.pdfbox.cos.COSBase
import com.tom_roush.pdfbox.cos.COSDictionary
import com.tom_roush.pdfbox.cos.COSName
import com.tom_roush.pdfbox.cos.COSStream
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.PDResources
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.font.PDFont
import com.tom_roush.pdfbox.pdmodel.font.PDType0Font
import com.tom_roush.pdfbox.pdmodel.font.PDType1Font
import com.tom_roush.pdfbox.pdmodel.graphics.form.PDFormXObject
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.pdmodel.graphics.state.PDExtendedGraphicsState
import com.tom_roush.pdfbox.pdmodel.graphics.state.RenderingMode
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDCheckBox
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDChoice
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDField
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDRadioButton
import com.tom_roush.pdfbox.pdmodel.interactive.form.PDTextField
import com.tom_roush.pdfbox.text.PDFTextStripper
import com.tom_roush.pdfbox.util.Matrix
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.IdentityHashMap
import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * The 1.2 tools: OCR, redaction, form filling, the privacy cleaner, page numbers and
 * watermarks. Same rules as [PdfOps]: read inputs, write one new file, no network.
 */
object PdfExtras {
    private lateinit var appContext: Context

    fun init(context: Context) {
        appContext = context.applicationContext
    }

    // ---------------------------------------------------------------- the page as shown

    /**
     * A page as the reader sees it (turned by its /Rotate), with a way to draw on it in
     * that upright space: origin bottom-left, [w] by [h] points.
     */
    private class Shown(page: PDPage) {
        private val box: PDRectangle = page.cropBox
        private val turn = ((page.rotation % 360) + 360) % 360
        val w: Float = if (turn == 90 || turn == 270) box.height else box.width
        val h: Float = if (turn == 90 || turn == 270) box.width else box.height

        fun enter(cs: PDPageContentStream) {
            val bw = box.width
            val bh = box.height
            cs.transform(Matrix(1f, 0f, 0f, 1f, box.lowerLeftX, box.lowerLeftY))
            cs.transform(
                when (turn) {
                    90 -> Matrix(0f, 1f, -1f, 0f, bw, 0f)
                    180 -> Matrix(-1f, 0f, 0f, -1f, bw, bh)
                    270 -> Matrix(0f, -1f, 1f, 0f, 0f, bh)
                    else -> Matrix(1f, 0f, 0f, 1f, 0f, 0f)
                }
            )
        }
    }

    private fun append(doc: PDDocument, page: PDPage) =
        PDPageContentStream(doc, page, PDPageContentStream.AppendMode.APPEND, true, true)

    /** Pictures of pages, upright as shown, from Android's own renderer. */
    private class Renderer(path: String) : AutoCloseable {
        private val fd = ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY)
        private val renderer = try {
            PdfRenderer(fd)
        } catch (e: SecurityException) {
            fd.close()
            throw PasswordException()
        }

        /** The page about [dpi], never wider or taller than [maxSide] pixels. */
        fun render(index: Int, dpi: Float, maxSide: Int): Bitmap {
            val page = renderer.openPage(index)
            try {
                var scale = dpi / 72f
                val longest = max(page.width, page.height) * scale
                if (longest > maxSide) scale *= maxSide / longest
                val w = max(1, (page.width * scale).roundToInt())
                val h = max(1, (page.height * scale).roundToInt())
                val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                bitmap.eraseColor(Color.WHITE)
                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                return bitmap
            } finally {
                page.close()
            }
        }

        override fun close() {
            try {
                renderer.close()
            } catch (_: Exception) {
            }
            try {
                fd.close()
            } catch (_: Exception) {
            }
        }
    }

    // ---------------------------------------------------------------- OCR

    private fun loadFont(doc: PDDocument, asset: String): PDFont =
        appContext.assets.open("flutter_assets/assets/fonts/$asset").use { PDType0Font.load(doc, it, true) }

    private fun hasDevanagari(s: String) = s.any { it in '\u0900'..'\u097F' || it in '\uA8E0'..'\uA8FF' }

    /** Keeps the characters [font] can write; others become spaces. */
    private fun encodable(font: PDFont, s: String, cache: MutableMap<Char, Boolean>): String {
        val out = StringBuilder(s.length)
        for (c in s) {
            val ok = cache.getOrPut(c) {
                try {
                    font.encode(c.toString())
                    true
                } catch (_: Exception) {
                    false
                }
            }
            out.append(if (ok) c else ' ')
        }
        return out.toString()
    }

    /**
     * Reads the words on pages that are only pictures (scans and photos) and writes them into
     * the page as invisible text, exactly over the words, so the PDF can be searched and its
     * text selected and copied. Pages that already have text keep it as is. The text of the
     * whole file comes back as "text".
     */
    fun ocr(input: String, output: String, hindi: Boolean, job: JobControl): Map<String, Any> {
        val recognizer: TextRecognizer = if (hindi) {
            TextRecognition.getClient(DevanagariTextRecognizerOptions.Builder().build())
        } else {
            TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        }
        try {
            PdfOps.open(input).use { doc ->
                Renderer(input).use { renderer ->
                    val latin = loadFont(doc, "Inter-Regular.ttf")
                    val devanagari = if (hindi) loadFont(doc, "NotoSansDevanagari-Regular.ttf") else null
                    val latinOk = HashMap<Char, Boolean>()
                    val devaOk = HashMap<Char, Boolean>()
                    val stripper = PDFTextStripper()
                    val text = StringBuilder()
                    var read = 0
                    val total = doc.numberOfPages
                    for (i in 0 until total) {
                        job.checkCancelled()
                        stripper.startPage = i + 1
                        stripper.endPage = i + 1
                        val existing = try {
                            stripper.getText(doc).trim()
                        } catch (_: Exception) {
                            ""
                        }
                        if (existing.length >= 25) {
                            text.append(existing).append("\n\n")
                            job.progress(i + 1, total)
                            continue
                        }
                        val bitmap = renderer.render(i, 300f, 2600)
                        val pixelsW = bitmap.width
                        val pixelsH = bitmap.height
                        val found = try {
                            Tasks.await(recognizer.process(InputImage.fromBitmap(bitmap, 0)))
                        } finally {
                            bitmap.recycle()
                        }
                        val page = doc.getPage(i)
                        val shown = Shown(page)
                        val sx = shown.w / pixelsW
                        val sy = shown.h / pixelsH
                        val lines = found.textBlocks.flatMap { it.lines }
                        if (lines.isNotEmpty()) read++
                        append(doc, page).use { cs ->
                            cs.saveGraphicsState()
                            shown.enter(cs)
                            for (line in lines) {
                                val r = line.boundingBox ?: continue
                                val useDeva = devanagari != null && hasDevanagari(line.text)
                                val font = if (useDeva) devanagari!! else latin
                                val words = encodable(font, line.text, if (useDeva) devaOk else latinOk).trimEnd()
                                if (words.isBlank()) continue
                                val height = (r.bottom - r.top) * sy
                                val width = (r.right - r.left) * sx
                                if (height <= 0f || width <= 0f) continue
                                val size = height * 0.8f
                                val natural = font.getStringWidth(words) / 1000f * size
                                if (natural <= 0f) continue
                                cs.beginText()
                                cs.setRenderingMode(RenderingMode.NEITHER)
                                cs.setFont(font, size)
                                cs.setHorizontalScaling(width / natural * 100f)
                                cs.newLineAtOffset(r.left * sx, shown.h - r.bottom * sy + height * 0.2f)
                                cs.showText(words)
                                cs.endText()
                            }
                            cs.restoreGraphicsState()
                        }
                        if (found.text.isNotBlank()) text.append(found.text.trim()).append("\n\n")
                        job.progress(i + 1, total)
                    }
                    val result = PdfOps.save(doc, output)
                    val all = text.toString().trim()
                    return result + mapOf(
                        "text" to (if (all.length > 1_000_000) all.substring(0, 1_000_000) else all),
                        "report" to listOf("$read of $total pages read")
                    )
                }
            }
        } finally {
            recognizer.close()
        }
    }

    // ---------------------------------------------------------------- redaction

    /**
     * Hides areas for good. Every page with a box becomes a picture of itself with black
     * boxes painted in, so the text, pictures and links under a box are gone from the file,
     * not just covered. Pages without boxes are kept as they are.
     */
    fun redact(input: String, output: String, boxes: List<Map<String, Any>>, job: JobControl): Map<String, Any> {
        val byPage = boxes.groupBy { (it["page"] as Number).toInt() }
        PdfOps.open(input).use { doc ->
            Renderer(input).use { renderer ->
                val black = Paint().apply { color = Color.BLACK; style = Paint.Style.FILL }
                var done = 0
                for ((index, list) in byPage.toSortedMap()) {
                    job.checkCancelled()
                    if (index < 0 || index >= doc.numberOfPages) continue
                    val old = doc.getPage(index)
                    val shown = Shown(old)
                    val bitmap = renderer.render(index, 200f, 2800)
                    val canvas = Canvas(bitmap)
                    val bw = bitmap.width.toFloat()
                    val bh = bitmap.height.toFloat()
                    for (b in list) {
                        val x = (b["x"] as Number).toFloat()
                        val y = (b["y"] as Number).toFloat()
                        val w = (b["w"] as Number).toFloat()
                        val h = (b["h"] as Number).toFloat()
                        // A pixel extra on each side so no edge of a letter survives.
                        canvas.drawRect(RectF(x * bw - 2, y * bh - 2, (x + w) * bw + 2, (y + h) * bh + 2), black)
                    }
                    val image = JPEGFactory.createFromImage(doc, bitmap, 0.88f)
                    bitmap.recycle()
                    val fresh = PDPage(PDRectangle(shown.w, shown.h))
                    doc.pages.insertBefore(fresh, old)
                    doc.pages.remove(old)
                    PDPageContentStream(doc, fresh).use { it.drawImage(image, 0f, 0f, shown.w, shown.h) }
                    done++
                    job.progress(done, byPage.size)
                }
                return PdfOps.save(doc, output)
            }
        }
    }

    // ---------------------------------------------------------------- forms

    private fun fieldsOf(doc: PDDocument): List<PDField> =
        doc.documentCatalog.acroForm?.fieldTree?.toList() ?: emptyList()

    /** The fillable fields of a form, in the file's order. */
    fun formFields(path: String): Map<String, Any> {
        PdfOps.open(path).use { doc ->
            val form = doc.documentCatalog.acroForm
            val list = fieldsOf(doc).mapNotNull { f ->
                val base = mapOf(
                    "name" to f.fullyQualifiedName,
                    "label" to (f.alternateFieldName?.takeIf { it.isNotBlank() } ?: f.partialName ?: f.fullyQualifiedName),
                    "readOnly" to f.isReadOnly
                )
                when (f) {
                    is PDTextField -> base + mapOf(
                        "type" to "text", "value" to (f.value ?: ""), "multiline" to f.isMultiline,
                        "max" to f.maxLen
                    )
                    is PDCheckBox -> base + mapOf("type" to "check", "value" to f.isChecked)
                    is PDRadioButton -> base + mapOf(
                        "type" to "radio", "value" to (f.value ?: ""), "options" to f.onValues.toList()
                    )
                    is PDChoice -> base + mapOf(
                        "type" to "choice", "value" to (f.value.firstOrNull() ?: ""),
                        "options" to f.optionsDisplayValues, "values" to f.optionsExportValues
                    )
                    else -> null // signatures, buttons
                }
            }
            return mapOf("fields" to list, "xfa" to (form?.xfa != null && list.isEmpty()))
        }
    }

    /** Fills a form with [values] (by field name); [flatten] makes the answers part of the page. */
    fun fillForm(input: String, output: String, values: Map<String, Any?>, flatten: Boolean): Map<String, Any> {
        PdfOps.open(input).use { doc ->
            val form = doc.documentCatalog.acroForm ?: throw IllegalArgumentException("no form")
            var raw = false
            for (f in fieldsOf(doc)) {
                if (f.isReadOnly || !values.containsKey(f.fullyQualifiedName)) continue
                val v = values[f.fullyQualifiedName]
                when (f) {
                    is PDCheckBox -> if (v == true) f.check() else f.unCheck()
                    is PDRadioButton -> (v as? String)?.takeIf { it in f.onValues }?.let { f.setValue(it) }
                    is PDChoice -> (v as? String)?.let { f.setValue(it) }
                    is PDTextField -> {
                        val s = v as? String ?: ""
                        try {
                            f.setValue(s)
                        } catch (_: Exception) {
                            // The form's font cannot draw these letters (for example Hindi):
                            // keep the answer and let the PDF reader draw it.
                            f.cosObject.setString(COSName.V, s)
                            raw = true
                        }
                    }
                }
            }
            val notes = mutableListOf<String>()
            if (raw) {
                form.needAppearances = true
                notes.add("Some answers use letters the form's font lacks; most PDF apps still show them.")
            } else if (flatten) {
                form.flatten()
            }
            return PdfOps.save(doc, output) + mapOf("report" to notes)
        }
    }

    // ---------------------------------------------------------------- privacy cleaner

    /** JPEG segments that carry camera, place and editing details (EXIF, GPS, XMP, IPTC, comments). */
    private fun stripJpeg(data: ByteArray): ByteArray? {
        if (data.size < 4 || data[0] != 0xFF.toByte() || data[1] != 0xD8.toByte()) return null
        val out = ByteArrayOutputStream(data.size)
        out.write(data, 0, 2)
        var i = 2
        var removed = false
        while (i + 4 <= data.size) {
            if (data[i] != 0xFF.toByte()) return null
            val marker = data[i + 1].toInt() and 0xFF
            if (marker == 0xDA) break // start of the picture itself: copy the rest
            if (marker == 0xFF) {
                i++
                continue
            }
            val len = ((data[i + 2].toInt() and 0xFF) shl 8) or (data[i + 3].toInt() and 0xFF)
            if (len < 2 || i + 2 + len > data.size) return null
            // Keep APP0 (JFIF) and APP14 (Adobe colour), drop the other APPn and comments.
            val drop = (marker in 0xE1..0xED) || marker == 0xEF || marker == 0xFE
            if (drop) removed = true else out.write(data, i, 2 + len)
            i += 2 + len
        }
        if (!removed) return null
        out.write(data, i, data.size - i)
        return out.toByteArray()
    }

    private fun isDct(stream: COSStream): Boolean {
        val filter = stream.getDictionaryObject(COSName.FILTER)
        return filter == COSName.DCT_DECODE || (filter is COSArray && filter.size() == 1 && filter.getObject(0) == COSName.DCT_DECODE)
    }

    private class CleanCount {
        var photos = 0
        var metadata = 0
    }

    private fun cleanResources(res: PDResources, seen: IdentityHashMap<COSBase, Boolean>, count: CleanCount, depth: Int) {
        if (depth > 6) return
        for (name in res.xObjectNames.toList()) {
            val x = try {
                res.getXObject(name)
            } catch (_: Exception) {
                null
            } ?: continue
            val stream = x.cosObject as? COSStream ?: continue
            if (seen.put(stream, true) != null) continue
            if (stream.containsKey(COSName.METADATA)) {
                stream.removeItem(COSName.METADATA)
                count.metadata++
            }
            when (x) {
                is PDImageXObject -> if (isDct(stream)) {
                    val raw = try {
                        stream.createRawInputStream().use { it.readBytes() }
                    } catch (_: Exception) {
                        null
                    }
                    val clean = raw?.let { stripJpeg(it) }
                    if (clean != null) {
                        stream.createRawOutputStream().use { it.write(clean) }
                        count.photos++
                    }
                }
                is PDFormXObject -> x.resources?.let { cleanResources(it, seen, count, depth + 1) }
            }
        }
    }

    /**
     * Removes what a PDF says about who made it and where: title, author, app and dates,
     * hidden XMP metadata, camera and GPS details inside photos, attached files and scripts.
     * What the pages show is not changed. Returns a list of what was removed as "report".
     */
    fun clean(input: String, output: String, job: JobControl): Map<String, Any> {
        PdfOps.open(input).use { doc ->
            val report = mutableListOf<String>()
            val info = doc.document.trailer.getDictionaryObject(COSName.INFO) as? COSDictionary
            if (info != null && info.size() > 0) {
                val names = info.keySet().map { it.name }
                report.add("Document details: " + names.joinToString(", "))
            }
            doc.document.trailer.removeItem(COSName.INFO)
            val catalog = doc.documentCatalog.cosObject
            var metadata = 0
            if (catalog.containsKey(COSName.METADATA)) {
                catalog.removeItem(COSName.METADATA)
                metadata++
            }
            for (key in listOf("PieceInfo", "AA")) {
                if (catalog.containsKey(COSName.getPDFName(key))) catalog.removeItem(COSName.getPDFName(key))
            }
            val open = catalog.getDictionaryObject(COSName.OPEN_ACTION)
            if (open is COSDictionary && open.getDictionaryObject(COSName.S) == COSName.JAVA_SCRIPT) {
                catalog.removeItem(COSName.OPEN_ACTION)
                report.add("A script that ran when the file opened")
            }
            (catalog.getDictionaryObject(COSName.NAMES) as? COSDictionary)?.let { names ->
                if (names.containsKey(COSName.EMBEDDED_FILES)) {
                    names.removeItem(COSName.EMBEDDED_FILES)
                    report.add("Attached files")
                }
                if (names.containsKey(COSName.JAVA_SCRIPT)) {
                    names.removeItem(COSName.JAVA_SCRIPT)
                    report.add("Scripts")
                }
            }
            val count = CleanCount()
            val seen = IdentityHashMap<COSBase, Boolean>()
            val total = doc.numberOfPages
            for (i in 0 until total) {
                job.checkCancelled()
                val page = doc.getPage(i)
                val pc = page.cosObject
                if (pc.containsKey(COSName.METADATA)) {
                    pc.removeItem(COSName.METADATA)
                    metadata++
                }
                if (pc.containsKey(COSName.getPDFName("PieceInfo"))) pc.removeItem(COSName.getPDFName("PieceInfo"))
                page.resources?.let { cleanResources(it, seen, count, 0) }
                job.progress(i + 1, total)
            }
            metadata += count.metadata
            if (metadata > 0) report.add("Hidden metadata (XMP) in $metadata places")
            if (count.photos > 0) {
                report.add("Camera, location (GPS) and date details in ${count.photos} photo${if (count.photos == 1) "" else "s"}")
            }
            // A fresh document ID, so the file cannot be matched to the original by its ID.
            doc.document.trailer.removeItem(COSName.ID)
            return PdfOps.save(doc, output) + mapOf("report" to report)
        }
    }

    // ---------------------------------------------------------------- page numbers, watermark

    /**
     * Writes page numbers. [position] is "bottom-center", "bottom-right" or "top-right";
     * [format] is "n", "page-n", "n-of-total" or "page-n-of-total".
     */
    fun pageNumbers(
        input: String, output: String, position: String, format: String,
        start: Int, skipFirst: Boolean, size: Float, job: JobControl
    ): Map<String, Any> {
        PdfOps.open(input).use { doc ->
            val font = PDType1Font.HELVETICA
            val total = doc.numberOfPages
            val first = if (skipFirst) 1 else 0
            val last = start + (total - first) - 1
            for (i in first until total) {
                job.checkCancelled()
                val n = start + (i - first)
                val text = when (format) {
                    "page-n" -> "Page $n"
                    "n-of-total" -> "$n / $last"
                    "page-n-of-total" -> "Page $n of $last"
                    else -> "$n"
                }
                val page = doc.getPage(i)
                val shown = Shown(page)
                val margin = max(18f, min(shown.w, shown.h) * 0.045f)
                val tw = font.getStringWidth(text) / 1000f * size
                val x = when (position) {
                    "bottom-right", "top-right" -> shown.w - margin - tw
                    else -> (shown.w - tw) / 2f
                }
                val y = if (position == "top-right") shown.h - margin - size * 0.7f else margin
                append(doc, page).use { cs ->
                    cs.saveGraphicsState()
                    shown.enter(cs)
                    cs.setNonStrokingColor(0.2f, 0.2f, 0.2f)
                    cs.beginText()
                    cs.setFont(font, size)
                    cs.newLineAtOffset(x, y)
                    cs.showText(text)
                    cs.endText()
                    cs.restoreGraphicsState()
                }
                job.progress(i + 1, total)
            }
            return PdfOps.save(doc, output)
        }
    }

    /**
     * Writes [text] across every page, see-through. [scale] is the share of the page the text
     * spans (0.3 to 0.9); [color] is "grey", "red" or "blue".
     */
    fun watermark(
        input: String, output: String, text: String, opacity: Float, scale: Float,
        diagonal: Boolean, color: String, job: JobControl
    ): Map<String, Any> {
        if (text.isBlank()) throw IllegalArgumentException("empty watermark")
        PdfOps.open(input).use { doc ->
            val font = PDType1Font.HELVETICA_BOLD
            val unit = font.getStringWidth(text) / 1000f
            val (r, g, b) = when (color) {
                "red" -> Triple(0.85f, 0.1f, 0.1f)
                "blue" -> Triple(0.1f, 0.3f, 0.85f)
                else -> Triple(0.45f, 0.45f, 0.45f)
            }
            val gs = PDExtendedGraphicsState().apply {
                nonStrokingAlphaConstant = opacity.coerceIn(0.05f, 1f)
            }
            val total = doc.numberOfPages
            for (i in 0 until total) {
                job.checkCancelled()
                val page = doc.getPage(i)
                val shown = Shown(page)
                val span = if (diagonal) sqrt(shown.w * shown.w + shown.h * shown.h) else shown.w
                val size = min(span * scale.coerceIn(0.2f, 0.95f) / unit, shown.h * 0.4f)
                val angle = if (diagonal) atan2(shown.h.toDouble(), shown.w.toDouble()) else 0.0
                append(doc, page).use { cs ->
                    cs.saveGraphicsState()
                    shown.enter(cs)
                    cs.setGraphicsStateParameters(gs)
                    cs.setNonStrokingColor(r, g, b)
                    cs.transform(Matrix.getRotateInstance(angle, shown.w / 2f, shown.h / 2f))
                    cs.beginText()
                    cs.setFont(font, size)
                    cs.newLineAtOffset(-unit * size / 2f, -size * 0.35f)
                    cs.showText(text)
                    cs.endText()
                    cs.restoreGraphicsState()
                }
                job.progress(i + 1, total)
            }
            return PdfOps.save(doc, output)
        }
    }
}
