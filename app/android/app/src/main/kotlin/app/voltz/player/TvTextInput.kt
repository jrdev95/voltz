package app.voltz.player

import android.app.Activity
import android.content.Context
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.text.Editable
import android.text.InputType
import android.text.TextUtils
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.WindowInsets
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * TV: um campo de texto do próprio Android, posto em cima do campo desenhado
 * pelo Flutter. Com o do Flutter, as setas do controle vão para o app, e não
 * para o teclado da TV (flutter/flutter#154924).
 */
class TvTextInput(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "voltz/text")
    private val keyboard = activity.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
    private var active: Field? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    show(call)
                    result.success(null)
                }
                "move" -> {
                    active?.let { it.layoutParams = place(call) }
                    result.success(null)
                }
                "close" -> {
                    close(tell = false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun place(call: MethodCall): FrameLayout.LayoutParams {
        fun px(name: String) = (call.argument<Double>(name) ?: 0.0).toInt()
        return FrameLayout.LayoutParams(px("width"), px("height"), Gravity.TOP or Gravity.LEFT).apply {
            leftMargin = px("left")
            topMargin = px("top")
        }
    }

    private fun show(call: MethodCall) {
        close(tell = false)
        val scale = (call.argument<Double>("scale") ?: 1.0).toFloat()
        val edit = Field(activity)
        active = edit
        edit.apply {
            setSingleLine()
            ellipsize = TextUtils.TruncateAt.END
            inputType = when (call.argument<String>("kind")) {
                "number" -> InputType.TYPE_CLASS_NUMBER
                "url" -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
                else -> InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            }
            imeOptions = EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_EXTRACT_UI or
                if (call.argument<Boolean>("search") == true) EditorInfo.IME_ACTION_SEARCH else EditorInfo.IME_ACTION_DONE
            setTextSize(TypedValue.COMPLEX_UNIT_PX, 15 * scale)
            setTextColor(Color.WHITE)
            setHintTextColor(0x99FFFFFF.toInt())
            hint = call.argument<String>("hint")
            gravity = Gravity.CENTER_VERTICAL
            val side = (18 * scale).toInt()
            setPadding(side, 0, side, 0)
            background = GradientDrawable().apply {
                setColor(0xFF2C2C2C.toInt())
                cornerRadius = (call.argument<Double>("radius") ?: 0.0).toFloat()
                setStroke((2 * scale).toInt(), Color.WHITE)
            }
            setText(call.argument<String>("text") ?: "")
            setSelection(text.length)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) {
                    if (active === edit) channel.invokeMethod("changed", s?.toString() ?: "")
                }
            })
            setOnEditorActionListener { _, _, event ->
                // Teclado físico manda o aperto e a soltura; vale só o aperto.
                if (event == null || event.action == KeyEvent.ACTION_DOWN) {
                    channel.invokeMethod("submitted", text.toString())
                }
                true
            }
            setOnKeyListener { _, code, event -> onKey(code, event) }
        }
        activity.addContentView(edit, place(call))
        edit.requestFocus()
        // Só depois de o campo estar na janela o teclado aceita abrir.
        edit.post { if (active === edit) keyboard.showSoftInput(edit, 0) }
    }

    /** Teclas que o teclado da TV não quis. */
    private fun onKey(code: Int, event: KeyEvent): Boolean {
        val edit = active ?: return false
        val down = event.action == KeyEvent.ACTION_DOWN
        return when (code) {
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_BUTTON_A -> {
                if (down) keyboard.showSoftInput(edit, 0)
                true
            }
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN -> {
                // Com o teclado aberto, a seta na borda dele não pode fechar nada.
                if (down && !keyboardOpen(edit)) close(tell = true)
                true
            }
            else -> false
        }
    }

    private fun keyboardOpen(view: View): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.R ||
            view.rootWindowInsets?.isVisible(WindowInsets.Type.ime()) != false

    /** Tira o campo e devolve o controle ao Flutter. */
    fun close(tell: Boolean) {
        val edit = active ?: return
        active = null
        keyboard.hideSoftInputFromWindow(edit.windowToken, 0)
        activity.findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)?.requestFocus()
        (edit.parent as? FrameLayout)?.removeView(edit)
        if (tell) channel.invokeMethod("closed", null)
    }

    /** O Voltar chega aqui antes do teclado: um aperto fecha os dois. */
    private inner class Field(context: Context) : EditText(context) {
        override fun onKeyPreIme(keyCode: Int, event: KeyEvent): Boolean {
            if (keyCode != KeyEvent.KEYCODE_BACK) return super.onKeyPreIme(keyCode, event)
            if (event.action == KeyEvent.ACTION_UP) close(tell = true)
            return true
        }
    }
}
