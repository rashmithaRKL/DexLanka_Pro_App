package com.dexlanka.pro

import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    /** Back on Home keeps the signed-in app in the background instead of ending the session. */
    override fun finish() {
        if (!isTaskRoot || !moveTaskToBack(true)) super.finish()
    }
}
