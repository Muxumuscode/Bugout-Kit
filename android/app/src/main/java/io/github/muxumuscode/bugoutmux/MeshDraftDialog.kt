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
        label(l("Local drafts only. Nothing is sent. Use test text.",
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
            current = null
        }
        dialog.show()

        fun update(value: String?) {
            save.isEnabled = false
            draft.isEnabled = false
            runWork {
                val result = runCatching {
                    val storage = vault()
                    if (value == null) storage.history(peer.card) else storage.append(peer.card, value)
                }
                activity.runOnUiThread {
                    if (activity.isDestroyed || current !== dialog || !dialog.isShowing) return@runOnUiThread
                    result.onSuccess { rows ->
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
                        draft.isEnabled = room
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
