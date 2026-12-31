package io.github.muxumuscode.bugoutmux

import android.app.Activity
import android.app.AlertDialog
import android.text.InputFilter
import android.text.InputType
import android.view.View
import android.view.WindowManager
import android.widget.*

internal class MeshDraftDialog(private val activity: Activity, private val spanish: Boolean,
    private val runWork: (() -> Unit) -> Unit = { work -> Thread { work() }.start() }) {
    private fun l(en: String, es: String) = if (spanish) es else en
    private var current: AlertDialog? = null
    fun close() { current?.dismiss() }

    fun open(own: MeshIdentityCard, peer: MeshContactDirectory.Contact,
             vault: () -> MeshDraftVault = { MeshDraftVault.forApp(activity, own) }) {
        check(BuildConfig.MESH_FIELD5)
        if (current != null) return
        val pad = (16 * activity.resources.displayMetrics.density).toInt()
        val body = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        }
        fun label(value: String) = TextView(activity).apply {
            text = value
            textSize = 16f
            body.addView(this)
        }
        if (BuildConfig.MESH_DIRECT) label(l("Save draft stays local. Direct send uses the typed text only. Test data only.",
            "Guardar borrador es local. Solo se transmite el texto escrito al enviar. Usa datos de prueba."))
        else label(l("Local drafts only. Nothing is sent. Use test text.",
            "Solo borradores locales. No se env\u00eda nada. Usa texto de prueba."))
        label(peer.card.fingerprint.chunked(4).joinToString(" "))
        val status = label(l("Opening...", "Abriendo..."))
        status.accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        val draft = EditText(activity).apply {
            hint = l("Write a test draft", "Escribe un borrador de prueba")
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = android.view.inputmethod.EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
            filters = arrayOf(InputFilter.LengthFilter(1400))
            isSaveEnabled = false
            isEnabled = false
            body.addView(this)
        }
        val save = Button(activity).apply {
            text = l("Save draft", "Guardar borrador")
            isEnabled = false
            body.addView(this)
        }
        val address = EditText(activity).apply {
            hint = l("Other device Wi-Fi address", "Direcci\u00f3n Wi-Fi del otro dispositivo")
            isSaveEnabled = false
            filters = arrayOf(InputFilter.LengthFilter(15))
        }
        val receive = Button(activity).apply { text = l("Receive once", "Recibir una vez") }
        val send = Button(activity).apply { text = l("Send directly", "Enviar directamente") }
        val directStatus = TextView(activity)
        val directHistory = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        if (BuildConfig.MESH_DIRECT) {
            label(l("Direct test only. Use the same Wi-Fi. Stored does not mean read.",
                    "Prueba directa. Usen la misma Wi-Fi. Guardado no significa le\u00eddo."))
            listOf(address, receive, send, directStatus, directHistory).forEach { body.addView(it) }
        }
        var operation: MeshDirect? = null
        fun controls(enabled: Boolean) {
            send.isEnabled = enabled
            receive.isEnabled = enabled
            address.isEnabled = enabled
        }
        controls(false)
        fun render(rows: List<MeshDraftVault.Entry>) {
            directHistory.removeAllViews()
            rows.asReversed().forEach { row ->
                directHistory.addView(TextView(activity).apply {
                    text = (if (row.incoming) l("Received", "Recibido") else l("Stored by peer", "Guardado por el contacto")) +
                        "\n" + row.text
                    textSize = 16f
                    setPadding(0, pad, 0, pad)
                })
            }
            controls(rows.size < MeshDraftVault.LIMIT)
            if (rows.size == MeshDraftVault.LIMIT) directStatus.text = l("Direct history full", "Historial lleno")
        }
        var draftRoom = false
        val cancelled = java.util.concurrent.atomic.AtomicBoolean()
        val history = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            body.addView(this)
        }
        val dialog = AlertDialog.Builder(activity).setTitle(peer.name)
            .setView(ScrollView(activity).apply { addView(body) })
            .setPositiveButton(l("Close", "Cerrar"), null).create()
        current = dialog
        dialog.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        dialog.setOnDismissListener {
            draft.text.clear()
            history.removeAllViews()
            directHistory.removeAllViews()
            synchronized(dialog) {
                cancelled.set(true)
                runCatching { operation?.close() }
            }
            current = null
        }
        dialog.show()

        fun transfer(sending: Boolean) {
            val value = draft.text.toString()
            val ip = address.text.toString().trim()
            if (sending && (value.isBlank() || value.toByteArray().size > 1400)) {
                directStatus.text = l("Enter up to 1400 bytes", "Escribe hasta 1400 bytes")
                return
            }
            controls(false)
            draft.isEnabled = false
            save.isEnabled = false
            directStatus.text = l("Connecting...", "Conectando...")
            runWork {
                val result = runCatching {
                    val storage = vault()
                    check(storage.conversation(peer.card).size < MeshDraftVault.LIMIT)
                    val destination = if (sending) MeshLink.address(ip) else null
                    val link = MeshDirect.device(own, peer.card, storage)
                    synchronized(dialog) {
                        if (cancelled.get()) { link.close(); error("Closed") }
                        operation = link
                    }
                    link.use {
                        if (sending) {
                            val target = checkNotNull(destination)
                            val (network, _) = MeshDirect.wifi(activity, target)
                            network.socketFactory.createSocket().use { raw ->
                                it.send(raw, java.net.InetSocketAddress(target, MeshDirect.PORT), value)
                            }
                        } else {
                            val (_, local) = MeshDirect.wifi(activity)
                            java.net.ServerSocket(MeshDirect.PORT, 1, local).use { server ->
                                it.receive(server) {
                                    activity.runOnUiThread {
                                        if (current === dialog) directStatus.text =
                                            l("Waiting 30 seconds at ", "Esperando 30 segundos en ") + local.hostAddress
                                    }
                                }
                            }
                        }
                    }
                    storage.conversation(peer.card)
                }
                activity.runOnUiThread {
                    if (current !== dialog || activity.isDestroyed) return@runOnUiThread
                    save.isEnabled = draftRoom
                    draft.isEnabled = true
                    result.onSuccess {
                        if (sending) draft.text.clear()
                        directStatus.text = if (sending) l("Stored by peer", "Guardado por el contacto")
                            else l("Received", "Recibido")
                        render(it)
                    }.onFailure {
                        controls(true)
                        directStatus.text = l("Unconfirmed. Check both histories before retrying.",
                            "Sin confirmar. Revisa ambos historiales antes de reintentar.")
                    }
                }
            }
        }
        if (BuildConfig.MESH_DIRECT) {
            send.setOnClickListener { transfer(true) }
            receive.setOnClickListener { transfer(false) }
        }
        fun update(value: String?) {
            controls(false)
            save.isEnabled = false
            draft.isEnabled = false
            runWork {
                val result = runCatching {
                    val storage = vault()
                    val direct = if (BuildConfig.MESH_DIRECT) storage.conversation(peer.card) else emptyList()
                    val rows = if (value == null) storage.history(peer.card) else storage.append(peer.card, value)
                    rows to direct
                }
                activity.runOnUiThread {
                    if (activity.isDestroyed || current !== dialog || !dialog.isShowing) return@runOnUiThread
                    result.onSuccess { (rows, direct) ->
                        if (BuildConfig.MESH_DIRECT) render(direct)
                        if (value != null) draft.text.clear()
                        history.removeAllViews()
                        rows.asReversed().forEach { item ->
                            history.addView(TextView(activity).apply {
                                text = l("Unsent", "Sin enviar") + "\n" + item
                                textSize = 16f
                                setPadding(0, pad, 0, pad)
                            })
                        }
                        val room = rows.size < MeshDraftVault.LIMIT
                        status.text = if (room) l("Saved here: ", "Guardados: ") + rows.size + " / 32"
                            else l("Full. All 32 drafts kept.", "Lleno. Se conservan los 32 borradores.")
                        save.isEnabled = room
                        draftRoom = room
                        draft.isEnabled = room || BuildConfig.MESH_DIRECT
                    }.onFailure {
                        status.text = l("Could not confirm storage. Reopen to check. No reset attempted.",
                            "No se pudo verificar el almacenamiento. Vuelve a abrir para revisar.")
                        draft.isEnabled = value != null
                    }
                }
            }
        }
        save.setOnClickListener {
            val value = draft.text.toString()
            if (value.isBlank() || value.toByteArray().size > 1400) {
                status.text = l("Enter text up to 1,400 UTF-8 bytes.", "Escribe hasta 1400 bytes UTF-8.")
            } else update(value)
        }
        update(null)
    }
}
