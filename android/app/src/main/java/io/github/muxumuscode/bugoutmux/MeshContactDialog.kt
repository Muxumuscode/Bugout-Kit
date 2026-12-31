package io.github.muxumuscode.bugoutmux

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.text.InputFilter
import android.text.InputType
import android.view.ViewGroup
import android.webkit.WebView
import android.widget.Button
import android.widget.CheckBox
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import org.json.JSONObject

/** Explicit local test UI. It never publishes contact data to the shared room. */
internal class MeshContactDialog(private val activity: Activity) {
    private var dialog: AlertDialog? = null
    private var loading = false
    private var spanish = false
    private fun l(en: String, es: String) = if (spanish) es else en
    private fun dp(n: Int) = (activity.resources.displayMetrics.density * n + .5f).toInt()
    private fun fingerprint(card: MeshIdentityCard) = card.fingerprint.chunked(4).joinToString(" ")

    fun open(es: Boolean) {
        if (loading || dialog?.isShowing == true || activity.isFinishing || activity.isDestroyed) return
        spanish = es
        loading = true
        Toast.makeText(activity, l("Opening contact test…", "Abriendo prueba de contactos…"), Toast.LENGTH_SHORT).show()
        Thread {
            val result = runCatching {
                val own = MeshDeviceIdentity.loadOrCreate().card
                val contacts = MeshContactDirectory.forApp(activity)
                val saved = contacts.list()
                val qr = activity.assets.open("web/vendor/qrcode.js").bufferedReader().use { it.readText() }
                Triple(own, contacts, Pair(saved, qr))
            }
            activity.runOnUiThread {
                loading = false
                if (activity.isDestroyed || activity.isFinishing) return@runOnUiThread
                result.onSuccess { show(it.first, it.second, it.third.first, it.third.second) }
                    .onFailure {
                        AlertDialog.Builder(activity).setTitle(l("Contact test unavailable", "Prueba de contactos no disponible"))
                            .setMessage(l("Could not open the device identity or saved contacts. No key was intentionally replaced. Keep using the public room.", "No se pudo abrir la identidad o los contactos guardados. No se reemplazó ninguna clave intencionalmente. Puedes seguir usando la sala pública."))
                            .setPositiveButton(android.R.string.ok, null).show()
                    }
            }
        }.start()
    }

    private fun show(own: MeshIdentityCard, directory: MeshContactDirectory,
                     initial: List<MeshContactDirectory.Contact>, qrScript: String) {
        val body = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(8), dp(16), dp(16))
        }
        val scroll = ScrollView(activity).apply { addView(body) }
        fun text(value: String, selectable: Boolean = false): TextView = TextView(activity).apply {
            text = value; textSize = 16f; setPadding(0, dp(5), 0, dp(5))
            setTextIsSelectable(selectable)
            body.addView(this)
        }
        fun button(value: String, callback: () -> Unit): Button = Button(activity).apply {
            text = value; setOnClickListener { callback() }; body.addView(this)
        }
        fun input(hintText: String, limit: Int): EditText = EditText(activity).apply {
            hint = hintText
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            filters = arrayOf(InputFilter.LengthFilter(limit))
            setSingleLine(false); maxLines = 4
            body.addView(this)
        }
        fun copy(title: String, value: String) {
            activity.getSystemService(ClipboardManager::class.java)
                ?.setPrimaryClip(ClipData.newPlainText(title, value))
            Toast.makeText(activity, l("Copied", "Copiado"), Toast.LENGTH_SHORT).show()
        }
        text(l("Experimental contact pairing. No private messages yet. The room remains public.",
            "Prueba de contactos. Todavía no hay mensajes privados. La sala sigue siendo pública."))
        text(l("Your public identity — scan or copy the code", "Tu identidad pública — escanea o copia el código"))
        // This separate offline WebView has no native bridge, no remote network, and only
        // the bundled QR library plus the canonical public card, never contact data.
        val qr = WebView(activity).apply {
            settings.javaScriptEnabled = true
            settings.blockNetworkLoads = true
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            setBackgroundColor(android.graphics.Color.WHITE)
            body.addView(this, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(220)))
            val page = "<!doctype html><meta name='viewport' content='width=device-width,initial-scale=1'>" +
                "<style>body{margin:0;background:white;text-align:center}svg{width:100%;height:216px;max-width:216px}</style>" +
                "<div id='qr'></div><script>" + qrScript + "</script><script>" +
                "var q=qrcode(0,'M');q.addData(" + JSONObject.quote(own.encoded) +
                ");q.make();document.getElementById('qr').innerHTML=q.createSvgTag(5,20);</script>"
            loadData(android.util.Base64.encodeToString(page.toByteArray(Charsets.UTF_8), android.util.Base64.NO_WRAP), "text/html", "base64")
        }
        val publicCopy = button(l("Copy my public code", "Copiar mi código público")) { copy("Mesh public code", own.encoded) }
        text(l("Your full fingerprint (compare in person):", "Tu huella digital completa (comparar en persona):"))
        if (BuildConfig.MESH_DIRECT) publicCopy.contentDescription =
            l("Copy my public code: ", "Copiar mi c\u00f3digo: ") + own.encoded
        text(fingerprint(own), true)
        button(l("Copy my fingerprint", "Copiar mi huella")) { copy("Mesh fingerprint", fingerprint(own)) }
        text(l("Add a contact", "Añadir contacto"))
        val name = input(l("Unique nickname on this phone", "Apodo único en este teléfono"), 40)
        val card = input(l("Paste the other phone's public code", "Pega el código público del otro teléfono"), 256)
        val fp = input(l("Enter their full fingerprint", "Introduce su huella completa"), 96)
        val compared = CheckBox(activity).apply {
            text = l("I compared all 64 fingerprint digits with the person directly.",
                "Comparé los 64 dígitos de la huella directamente con la persona.")
            body.addView(this)
        }
        lateinit var save: Button
        val status = TextView(activity).apply { textSize = 16f }
        val names = TextView(activity).apply { textSize = 16f; setTextIsSelectable(true) }
        val drafts = MeshDraftDialog(activity, spanish)
        val threads = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
        fun draw(contacts: List<MeshContactDirectory.Contact>) {
            threads.removeAllViews()
            if (BuildConfig.MESH_FIELD5) contacts.forEach { contact ->
                threads.addView(Button(activity).apply {
                    text = (if (BuildConfig.MESH_DIRECT) l("Direct test: ", "Prueba directa: ")
                        else l("Local drafts: ", "Borradores locales: ")) + contact.name
                    setOnClickListener { drafts.open(own, contact) }
                })
            }
            names.text = if (contacts.isEmpty()) l("No contacts saved", "No hay contactos guardados") else
                contacts.joinToString("\n\n") { it.name + "\n" + fingerprint(it.card) }
        }
        save = button(l("Verify and save contact", "Verificar y guardar contacto")) {
            if (!compared.isChecked) {
                status.text = l("Compare the full fingerprint with the person first.", "Primero compara la huella completa con la persona.")
                return@button
            }
            val nickname = name.text.toString()
            val code = card.text.toString()
            val confirmed = fp.text.toString()
            save.isEnabled = false
            status.text = l("Checking…", "Verificando…")
            Thread {
                val result = runCatching {
                    val outcome = directory.save(nickname, code, confirmed, own)
                    Pair(outcome, directory.list())
                }
                activity.runOnUiThread {
                    if (activity.isDestroyed || dialog?.isShowing != true || !save.isAttachedToWindow) return@runOnUiThread
                    save.isEnabled = true
                    result.onSuccess { (outcome, contacts) ->
                        status.text = when (outcome) {
                            MeshContactDirectory.Result.SAVED -> l("Contact saved. No live connection has been verified yet.", "Contacto guardado. Aún no se verificó una conexión en vivo.")
                            MeshContactDirectory.Result.ALREADY_SAVED -> l("This contact is already saved.", "Este contacto ya está guardado.")
                            MeshContactDirectory.Result.FINGERPRINT_MISMATCH -> l("Fingerprint does not match. Nothing saved.", "La huella no coincide. No se guardó nada.")
                            MeshContactDirectory.Result.KEY_CHANGED -> l("Different key for this nickname. Existing contact kept; do not trust the new key.", "Clave diferente para este apodo. Se conservó el contacto anterior; no confíes en la nueva clave.")
                            MeshContactDirectory.Result.SELF -> l("That is your own identity.", "Esa es tu propia identidad.")
                            MeshContactDirectory.Result.DUPLICATE_KEY -> l("This identity is already saved under another nickname.", "Esta identidad ya está guardada con otro apodo.")
                            MeshContactDirectory.Result.FULL -> l("Contact test limit reached.", "Se alcanzó el límite de contactos de prueba.")
                        }
                        if (outcome == MeshContactDirectory.Result.SAVED || outcome == MeshContactDirectory.Result.ALREADY_SAVED) {
                            name.text.clear(); card.text.clear(); fp.text.clear()
                        }
                        compared.isChecked = false
                        draw(contacts)
                    }.onFailure {
                        status.text = l("Invalid card, nickname, or storage failure. Check the saved list before retrying.",
                            "Código o apodo inválido, o error de almacenamiento. Revisa la lista antes de reintentar.")
                        compared.isChecked = false
                    }
                }
            }.start()
        }
        body.addView(status)
        text(l("Saved contact fingerprints (local only)", "Huellas de contactos guardados (solo local)"))
        body.addView(threads)
        body.addView(names)
        draw(initial)
        val d = AlertDialog.Builder(activity).setTitle(l("Contacts · Field 5 test", "Contactos · prueba Field 5"))
            .setView(scroll).setPositiveButton(l("Close", "Cerrar"), null).create()
        d.setOnDismissListener {
            drafts.close()
            body.removeView(qr); qr.destroy()
            if (dialog == d) dialog = null
        }
        dialog = d
        d.show()
    }

    fun close() { dialog?.dismiss() }
}
