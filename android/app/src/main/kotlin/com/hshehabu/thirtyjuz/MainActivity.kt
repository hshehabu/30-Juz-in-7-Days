package com.hshehabu.thirtyjuz

import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Ask for the screen's fastest refresh rate (90 or 120 Hz where there
        // is one), so scrolling and page turns are as smooth as the phone allows.
        val current = display?.mode ?: return
        val fastest = display?.supportedModes
            ?.filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            ?.maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.also { it.preferredDisplayModeId = fastest.modeId }
    }
}
