package com.music.amber.desktop

import com.music.amber.desktop.secrets.SecretServiceApi
import org.freedesktop.dbus.DBusPath
import org.freedesktop.dbus.connections.impl.DBusConnection
import org.freedesktop.dbus.connections.impl.DBusConnectionBuilder
import org.freedesktop.dbus.types.Variant

/** The platform's own password store, for the credentials this app holds. */
internal object DesktopSecretStore {

    /** Plain-text transport. */
    private const val PLAIN = "plain"

    private const val DEFAULT_COLLECTION = "/org/freedesktop/secrets/aliases/default"

    /**
     * Runs [block] with an open Secret Service session, or returns null.
     *
     * Secret Service is a Linux session-bus API. Elsewhere there is no bus to reach, and the failed
     * connect takes about ten seconds on macOS, which every account switch and sign-out paid.
     */
    private fun <T> withService(
        block: (DBusConnection, SecretServiceApi.Service, DBusPath) -> T?,
    ): T? = if (!DesktopPlatform.isLinux) null else runCatching {
        DBusConnectionBuilder.forSessionBus().withShared(false).build().use { connection ->
            val service = connection.getRemoteObject(
                SecretServiceApi.BUS_NAME,
                SecretServiceApi.SERVICE_PATH,
                SecretServiceApi.Service::class.java,
            )
            val session = service.OpenSession(PLAIN, Variant("")).session
            block(connection, service, session)
        }
    }.getOrElse {
        DesktopTrackLog.log("secret store unavailable: ${it.message}")
        null
    }

    private const val MAC_SERVICE = "Amber"

    private fun macAccount(attributes: Map<String, String>) = attributes["account"].orEmpty().ifBlank { "default" }

    private fun security(vararg args: String): Pair<Int, String>? = runCatching {
        val process = ProcessBuilder(listOf("/usr/bin/security") + args)
            .redirectErrorStream(false)
            .start()
        val out = process.inputStream.readBytes().toString(Charsets.UTF_8)
        process.errorStream.readBytes()
        process.waitFor() to out.trimEnd('\n', '\r')
    }.onFailure { DesktopTrackLog.log("keychain unavailable: ${it.message}") }.getOrNull()

    /** The first secret stored under [attributes], as bytes. */
    fun lookup(attributes: Map<String, String>): ByteArray? {
        if (DesktopPlatform.isMac) {
            val (code, out) = security("find-generic-password", "-a", macAccount(attributes), "-s", MAC_SERVICE, "-w") ?: return null
            return if (code == 0 && out.isNotBlank()) out.toByteArray(Charsets.UTF_8) else null
        }
        return lookupLinux(attributes)
    }

    private fun lookupLinux(attributes: Map<String, String>): ByteArray? = withService { _, service, session ->
        val found = service.SearchItems(attributes)
        val items = buildList {
            addAll(found.unlocked)
            if (found.locked.isNotEmpty()) {
                runCatching { service.Unlock(found.locked) }.getOrNull()?.let { addAll(it.unlocked) }
            }
        }
        if (items.isEmpty()) return@withService null
        service.GetSecrets(items, session).values.firstOrNull()?.value
    }

    /** Stores [secret] under [attributes], replacing whatever was there. */
    fun store(label: String, attributes: Map<String, String>, secret: ByteArray): Boolean {
        if (DesktopPlatform.isMac) {
            val result = security(
                "add-generic-password", "-U", "-a", macAccount(attributes), "-s", MAC_SERVICE,
                "-l", label, "-w", secret.toString(Charsets.UTF_8),
            )
            val saved = result?.first == 0
            if (!saved) DesktopTrackLog.log("keychain refused the session (status ${result?.first})")
            return saved
        }
        return storeLinux(label, attributes, secret)
    }

    private fun storeLinux(label: String, attributes: Map<String, String>, secret: ByteArray): Boolean =
        withService { connection, service, session ->
            val collection = runCatching { service.ReadAlias("default")?.path }
                .getOrNull()
                ?.takeIf { it.isNotBlank() && it != "/" }
                ?: DEFAULT_COLLECTION
            val properties = mapOf<String, Variant<*>>(
                "org.freedesktop.Secret.Item.Label" to Variant(label),
                "org.freedesktop.Secret.Item.Attributes" to Variant(attributes, "a{ss}"),
            )
            val item = connection.getRemoteObject(
                SecretServiceApi.BUS_NAME,
                collection,
                SecretServiceApi.Collection::class.java,
            )
            item.CreateItem(
                properties,
                SecretServiceApi.Secret(session, ByteArray(0), secret, "text/plain; charset=utf8"),
                true,
            )
            true
        } ?: false

    /** Forgets everything stored under [attributes]. */
    fun remove(attributes: Map<String, String>): Boolean {
        if (DesktopPlatform.isMac) {
            return security("delete-generic-password", "-a", macAccount(attributes), "-s", MAC_SERVICE)?.first == 0
        }
        return removeLinux(attributes)
    }

    private fun removeLinux(attributes: Map<String, String>): Boolean = withService { connection, service, _ ->
        val found = service.SearchItems(attributes)
        (found.unlocked + found.locked).forEach { path ->
            runCatching {
                connection.getRemoteObject(
                    SecretServiceApi.BUS_NAME,
                    path.path,
                    SecretServiceApi.Item::class.java,
                ).Delete()
            }
        }
        true
    } ?: false

    /** Whether a store is actually reachable, for the settings screen to say so. */
    fun isAvailable(): Boolean = if (DesktopPlatform.isMac) java.io.File("/usr/bin/security").canExecute() else withService { _, _, _ -> true } == true
}
