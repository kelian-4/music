package com.music.amber.ui.player

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import androidx.core.content.res.ResourcesCompat
import androidx.core.graphics.ColorUtils
import com.music.amber.R
import com.music.amber.ui.replay.paletteOf
import com.music.amber.ui.replay.Fonts
import com.music.amber.ui.replay.drawArtwork
import com.music.amber.ui.replay.ellipsised
import com.music.amber.ui.replay.loadBitmap
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal suspend fun renderLyricsShareCard(
    context: Context,
    card: LyricsShareRequest,
    story: Boolean = false,
): Bitmap = withContext(Dispatchers.Default) {
    val type = Fonts(context)
    val cover = card.artworkUrl?.let { loadBitmap(context, it) }
    val wash = paletteOf(cover).first()

    val furniture = CARD_PAD * 2 + BODY_GAP + CREDIT_H
    val room = MAX_CARD_H - INSET_Y * 2 - furniture
    val characters = card.lines.sumOf { if (it.isGap) 0 else it.text.length }
    val largest = when {
        characters < 100 -> 68f
        characters < 170 -> 60f
        else -> 52f
    }
    val plan = fittestPlan(type, card.lines, room, largest)
    val panelH = furniture + plan.content
    val cardH = if (story) maxOf(MAX_CARD_H, panelH + INSET_Y * 2) else panelH + INSET_Y * 2

    val bitmap = Bitmap.createBitmap(CARD_W, cardH.roundToInt(), Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    drawBlurredBackdrop(canvas, cover, wash, cardH)

    val top = (cardH - panelH) / 2
    val panel = RectF(INSET_X, top, CARD_W - INSET_X, top + panelH)
    val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    fill.color = ColorUtils.setAlphaComponent(ColorUtils.blendARGB(wash, Color.BLACK, 0.5f), 0xD9)
    canvas.drawRoundRect(panel, CARD_RADIUS, CARD_RADIUS, fill)

    val left = INSET_X + CARD_PAD
    var y = top + CARD_PAD
    for (row in plan.rows) {
        val baseline = y + row.gapBefore - row.paint.ascent()
        canvas.drawText(row.text, left, baseline, row.paint)
        y += row.gapBefore + row.height
    }

    val creditTop = top + CARD_PAD + plan.content + BODY_GAP
    drawArtwork(canvas, cover, card.song.title, left, creditTop + (CREDIT_H - THUMB) / 2, THUMB, false)
    val textX = left + THUMB + 36f
    val textRoom = CARD_W - INSET_X - CARD_PAD - textX
    val title = type.body(46f, Color.WHITE, bold = true)
    val wrapped = wrap(card.song.title, title, textRoom)
    val titleRows = if (wrapped.size <= 2) {
        wrapped
    } else {
        listOf(wrapped[0], ellipsised(wrapped.drop(1).joinToString(" "), title, textRoom))
    }
    val artist = type.body(44f, 0xE6FFFFFF.toInt())
    val brand = type.body(40f, 0x99FFFFFF.toInt())
    var line = creditTop + (CREDIT_H - (titleRows.size * 54f + 54f + 52f)) / 2
    for (row in titleRows) {
        canvas.drawText(row, textX, line - title.ascent(), title)
        line += 54f
    }
    canvas.drawText(ellipsised(card.song.artist, artist, textRoom), textX, line - artist.ascent(), artist)
    line += 54f
    ResourcesCompat.getDrawable(context.resources, R.drawable.ic_logo, null)?.mutate()?.let { logo ->
        val size = 38
        logo.setTint(0x99FFFFFF.toInt())
        logo.setBounds(textX.toInt(), line.toInt() + 6, textX.toInt() + size, line.toInt() + 6 + size)
        logo.draw(canvas)
    }
    canvas.drawText(BRAND, textX + 50f, line - brand.ascent(), brand)

    bitmap
}

private fun drawBlurredBackdrop(canvas: Canvas, cover: Bitmap?, wash: Int, height: Float) {
    canvas.drawColor(ColorUtils.blendARGB(wash, Color.BLACK, 0.25f))
    if (cover == null) return
    val tiny = Bitmap.createScaledBitmap(cover, 16, 16, true)
    val soft = Bitmap.createScaledBitmap(tiny, 96, 96, true)
    val side = maxOf(CARD_W.toFloat(), height)
    val x = (CARD_W - side) / 2
    val y = (height - side) / 2
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    canvas.drawBitmap(soft, Rect(0, 0, soft.width, soft.height), RectF(x, y, x + side, y + side), paint)
    canvas.drawColor(0x40000000)
}

private class Row(
    val text: String,
    val paint: Paint,
    val height: Float,
    val gapBefore: Float,
)

private class Plan(val rows: List<Row>) {
    val content: Float
        get() = rows.fold(0f) { total, row -> total + row.gapBefore + row.height }
}

private fun fittestPlan(
    type: Fonts,
    lines: List<LyricsShareLine>,
    room: Float,
    largest: Float,
): Plan {
    for (size in FIT_LADDER.filter { it <= largest }) {
        val plan = planAt(type, lines, size)
        if (plan.content <= room) return plan
    }
    return planAt(type, lines, FIT_LADDER.last())
}

/**
 * The rows at one [size], set in the face the lyrics panel draws with.
 *
 * SF Pro Display Heavy with the panel's tight tracking and its line advance,
 * carried over as the same ratios the panel's 34sp headline uses — so the card
 * reads as a still of that panel rather than as a different app quoting it.
 * Compose's tracking is absolute and `Paint`'s is a fraction of the size, hence
 * the divisions: -0.7 over 34 for the words, -0.7 over 20 for the smaller line
 * the panel hangs underneath them.
 */
private fun planAt(type: Fonts, lines: List<LyricsShareLine>, size: Float): Plan {
    val primary = type.heading(size, Color.WHITE).apply { letterSpacing = TRACKING }
    val subSize = (size * SUB_RATIO).coerceAtLeast(SUB_FLOOR)
    val secondary = type.heading(subSize, SUB_COLOR).apply { letterSpacing = SUB_TRACKING }

    val rows = mutableListOf<Row>()
    lines.forEachIndexed { index, line ->
        if (line.isGap) {
            // The skipped lines, as "(...)" — the conventional editorial mark
            // for an omission. Hung off the left edge with the words, smaller
            // and a dim grey. Keep its row compact so the marker follows the
            // preceding lyric closely; the regular gap on the next lyric line
            // provides the separation below it.
            val marker = type.body(size * 0.65f, 0x66FFFFFF.toInt())
            val markerHeight = marker.descent() - marker.ascent()
            rows += Row("(...)", marker, markerHeight, 0f)
            return@forEachIndexed
        }
        var firstOfLine = true
        fun add(text: String, paint: Paint, height: Float) {
            // One verse line is one paragraph: its first row carries the space
            // above it and its wraps sit tight underneath, so a phrase reads as
            // a block rather than as a list of separate sentences.
            val gap = when {
                rows.isEmpty() -> 0f
                firstOfLine && index > 0 -> size * 0.55f
                else -> 0f
            }
            rows += Row(text, paint, height, gap)
            firstOfLine = false
        }
        wrap(line.text, primary, CARD_CONTENT_W).forEach { add(it, primary, size * LEAD) }
        val sub = line.subText
        if (!sub.isNullOrBlank() && sub != line.text) {
            wrap(sub, secondary, CARD_CONTENT_W).forEach { add(it, secondary, subSize * SUB_LEAD) }
        }
    }
    return Plan(rows)
}

// ── Text ───────────────────────────────────────────────────────────────────

/**
 * Greedy wrap at [width], breaking wherever the line has to.
 *
 * Not a plain word-wrap: Japanese, Chinese and Korean lyrics carry no spaces at
 * all, and a wrapper that only split on spaces would hand the whole verse to
 * `drawText` and let it run off the card. `breakText` finds the character that
 * fits, and only then is the break walked back to a space — so scripts that keep
 * their words apart lose nothing, and scripts that don't still get several lines.
 */
private fun wrap(text: String, paint: Paint, width: Float): List<String> {
    val source = text.trim()
    if (source.isEmpty()) return listOf("")

    val out = mutableListOf<String>()
    var rest = source
    while (rest.isNotEmpty()) {
        val fit = paint.breakText(rest, true, width, null)
        if (fit <= 0) {
            out += rest
            break
        }
        // Walk back to the last space inside the fit, but only when something
        // still has to follow it — otherwise the fit is the whole string and
        // cutting at the space would drop the final word.
        val space = rest.lastIndexOf(' ', fit - 1)
        val take = if (space > 0 && fit < rest.length) space else fit
        if (take <= 0) {
            out += rest
            break
        }
        out += rest.substring(0, take).trimEnd()
        rest = rest.substring(take).trimStart()
    }
    return out.filter { it.isNotEmpty() }.ifEmpty { listOf("") }
}

private const val CARD_W = 1080
private const val MAX_CARD_H = 1920f

private const val INSET_X = 92f
private const val INSET_Y = 180f
private const val CARD_PAD = 48f
private const val CARD_RADIUS = 40f
private const val CARD_CONTENT_W = CARD_W - (INSET_X + CARD_PAD) * 2

private const val BODY_GAP = 56f
private const val CREDIT_H = 220f
private const val THUMB = 168f

private const val BRAND = "Amber"
private const val SUB_FLOOR = 24f

private val FIT_LADDER = floatArrayOf(68f, 60f, 52f, 46f, 40f, 36f, 32f)

// ── The panel's type, as ratios ────────────────────────────────────────────
// Every number here is one the lyrics panel uses, divided by the size it uses
// it at so it holds at whatever size the ladder lands on.

/** Tracking of the panel's headline: -0.7sp against its 34sp. */
private const val TRACKING = -0.7f / 34f

/** The same -0.7sp, against the 20sp it sets the line underneath in. */
private const val SUB_TRACKING = -0.7f / 20f

/** Line advance: 41sp over 34sp for the words, 25sp over 20sp for the sub. */
private const val LEAD = 41f / 34f
private const val SUB_LEAD = 25f / 20f

/** The sub-line against the words above it, and the white it is drawn in. */
private const val SUB_RATIO = 20f / 34f
private val SUB_COLOR = 0xD9FFFFFF.toInt()
