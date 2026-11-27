package dev.takip.takip

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import org.json.JSONObject

class QuickRecordActivity : Activity() {

    private var isTr = true

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // Kilit ekranı üstünde göster (şifre girmeden anında kayıt)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }

        setContentView(R.layout.activity_quick_record)

        val root = findViewById<View>(R.id.quick_record_root)
        val card = findViewById<View>(R.id.quick_record_card)
        val closeBtn = findViewById<View>(R.id.quick_close_btn)
        val openAppBtn = findViewById<View>(R.id.quick_open_app_btn)

        val prefs = getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val payloadStr = prefs.getString("payload", null)
        if (payloadStr != null) {
            try {
                val json = JSONObject(payloadStr)
                isTr = json.optBoolean("isTr", true)
            } catch (_: Exception) {}
        }

        findViewById<TextView>(R.id.quick_record_title)?.text = if (isTr) "Seyir • Hızlı Kayıt" else "Seyir • Quick Log"
        findViewById<TextView>(R.id.quick_record_desc)?.text = if (isTr) "Kaydetmek için bir öneriye dokun" else "Tap a suggestion to log right away"
        findViewById<TextView>(R.id.quick_suggestions_label)?.text = if (isTr) "Öneriler & Alışkanlıklar" else "Suggestions & habits"
        findViewById<TextView>(R.id.quick_open_app_btn)?.text = if (isTr) "Seyir uygulamasını aç ↗" else "Open Seyir ↗"

        // Kartın dışına dokunulduğunda kapat
        root.setOnClickListener { finish() }
        card.setOnClickListener { /* tüket */ }

        closeBtn.setOnClickListener { finish() }

        openAppBtn.setOnClickListener {
            val intent = Intent(this, MainActivity::class.java).apply {
                action = "es.antonborri.home_widget.action.LAUNCH"
                data = Uri.parse("takip://add")
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            startActivity(intent)
            finish()
        }

        loadSuggestionChips()
    }

    private fun loadSuggestionChips() {
        val container = findViewById<LinearLayout>(R.id.quick_chips_container)
        val label = findViewById<View>(R.id.quick_suggestions_label)
        val scroll = findViewById<View>(R.id.quick_chips_scroll)
        val desc = findViewById<TextView>(R.id.quick_record_desc)

        val prefs = getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
        val payloadStr = prefs.getString("payload", null)

        if (payloadStr == null) {
            label.visibility = View.GONE
            scroll.visibility = View.GONE
            desc?.text = if (isTr) "Uygulamadan sık yapılanları ekleyebilirsiniz." else "Add shortcuts from the app."
            return
        }

        try {
            val json = JSONObject(payloadStr)
            val items = json.optJSONArray("items")
            if (items == null || items.length() == 0) {
                label.visibility = View.GONE
                scroll.visibility = View.GONE
                desc?.text = if (isTr) "Uygulamadan sık yapılanları ekleyebilirsiniz." else "Add shortcuts from the app."
                return
            }

            container.removeAllViews()
            val density = resources.displayMetrics.density

            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                val id = item.getInt("id")
                val title = item.getString("t")
                val sub = item.optString("s", "")

                val chip = TextView(this).apply {
                    val labelText = if (sub.isNotEmpty()) "$title ($sub)" else title
                    text = labelText
                    setTextColor(Color.parseColor("#E2E8F0"))
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                    setBackgroundResource(R.drawable.quick_chip_bg)
                    gravity = Gravity.CENTER
                    val padH = (12 * density).toInt()
                    val padV = (8 * density).toInt()
                    setPadding(padH, padV, padH, padV)

                    val layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        marginEnd = (8 * density).toInt()
                    }
                    setLayoutParams(layoutParams)

                    setOnClickListener {
                        val uri = if (id < 0) {
                            Uri.parse("takip://repeat?actId=${-id}")
                        } else {
                            Uri.parse("takip://tap?id=$id")
                        }
                        sendBackgroundBroadcast(uri)
                        Toast.makeText(this@QuickRecordActivity, if (isTr) "✓ $title kaydedildi" else "✓ $title logged", Toast.LENGTH_SHORT).show()
                        finish()
                    }
                }
                container.addView(chip)
            }
        } catch (e: Exception) {
            e.printStackTrace()
            label.visibility = View.GONE
            scroll.visibility = View.GONE
        }
    }

    private fun sendBackgroundBroadcast(uri: Uri) {
        val intent = Intent(this, es.antonborri.home_widget.HomeWidgetBackgroundReceiver::class.java).apply {
            action = "es.antonborri.home_widget.action.BACKGROUND"
            data = uri
        }
        sendBroadcast(intent)
    }
}
