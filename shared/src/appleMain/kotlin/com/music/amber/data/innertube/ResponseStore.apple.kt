@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)

package com.music.amber.data.innertube

import kotlinx.cinterop.ExperimentalForeignApi
import platform.Foundation.NSCachesDirectory
import platform.Foundation.NSDate
import platform.Foundation.NSFileManager
import platform.Foundation.NSFileModificationDate
import platform.Foundation.NSString
import platform.Foundation.NSURL
import platform.Foundation.NSUserDomainMask
import platform.Foundation.create
import platform.Foundation.stringWithContentsOfFile
import platform.Foundation.timeIntervalSince1970
import platform.Foundation.writeToFile

private const val MAX_ENTRIES = 120

private const val CACHE_DIRECTORY = "innertube-responses"

private const val UTF8 = 4uL

internal actual fun responseStoreRead(name: String): StoredResponse? {
    val path = entryPath(name) ?: return null
    val manager = NSFileManager.defaultManager
    if (!manager.fileExistsAtPath(path)) return null
    val modified = modificationSeconds(path) ?: return null
    val text = NSString.stringWithContentsOfFile(path, UTF8, null)?.toString() ?: return null
    val age = ((NSDate().timeIntervalSince1970 - modified) * 1000).toLong().coerceAtLeast(0L)
    return StoredResponse(age, text)
}

internal actual fun responseStoreWrite(name: String, text: String) {
    val path = entryPath(name) ?: return
    NSString.create(string = text).writeToFile(path, true, UTF8, null)
    prune()
}

internal actual fun responseStoreClear() {
    directory()?.let { NSFileManager.defaultManager.removeItemAtPath(it, null) }
}

private fun modificationSeconds(path: String): Double? =
    (NSFileManager.defaultManager.attributesOfItemAtPath(path, null)?.get(NSFileModificationDate) as? NSDate)
        ?.timeIntervalSince1970

private fun prune() {
    val root = directory() ?: return
    val manager = NSFileManager.defaultManager
    val names = (manager.contentsOfDirectoryAtPath(root, null) as? List<*>)?.filterIsInstance<String>() ?: return
    if (names.size <= MAX_ENTRIES) return
    val dated = names.map { name -> name to (modificationSeconds("$root/$name") ?: 0.0) }.sortedBy { it.second }
    dated.take(names.size - MAX_ENTRIES).forEach { (name, _) ->
        manager.removeItemAtPath("$root/$name", null)
    }
}

private fun entryPath(name: String): String? {
    val root = directory() ?: return null
    return "$root/$name"
}

private fun directory(): String? {
    val base = NSFileManager.defaultManager.URLsForDirectory(NSCachesDirectory, NSUserDomainMask).firstOrNull() as? NSURL
        ?: return null
    val path = base.path ?: return null
    val directory = "$path/$CACHE_DIRECTORY"
    val manager = NSFileManager.defaultManager
    if (!manager.fileExistsAtPath(directory)) {
        manager.createDirectoryAtPath(directory, withIntermediateDirectories = true, attributes = null, error = null)
    }
    return directory
}
