package com.music.bitchord.data

object TrackLog {
    var sink: ((String) -> Unit)? = null
    fun d(tag: String, message: String) { sink?.invoke("$tag: $message") }
    fun w(tag: String, message: String) { sink?.invoke("$tag: $message") }
    fun e(tag: String, message: String) { sink?.invoke("$tag: $message") }
}
